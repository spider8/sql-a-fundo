import Foundation

/// A linha (ou linhas) que o painel "Versões da linha" acompanha, e que o roteiro devolve ao
/// valor original quando termina.
struct ConcurrencyWatch: Equatable, Sendable {
    enum Kind: Sendable { case integer, boolean }

    let table: String
    let ids: [Int]
    let column: String
    var kind: Kind = .integer

    var title: String {
        let list = ids.map(String.init).joined(separator: ", ")
        return ids.count == 1 ? "\(table), id = \(list)" : "\(table), id em (\(list))"
    }
}

/// Um roteiro do laboratório: passos em ordem, cada um numa das sessões.
struct ConcurrencyScenario: Identifiable, Hashable {
    struct Step: Hashable {
        let side: ConcurrencyLab.Side
        let sql: String
        var note: String?

        static func a(_ sql: String, _ note: String? = nil) -> Step { Step(side: .a, sql: sql, note: note) }
        static func b(_ sql: String, _ note: String? = nil) -> Step { Step(side: .b, sql: sql, note: note) }
    }

    let id: String
    let title: String
    let summary: String
    let watch: ConcurrencyWatch
    /// `{iso}` vira o nível escolhido; `:lido` vira o valor que a própria sessão leu por último.
    let steps: [Step]
    /// HTML curto, no estilo do guia.
    let explanation: String
    let outcomes: [ConcurrencyLab.Isolation: String]
    let chapter: (id: String, title: String)

    static func == (l: Self, r: Self) -> Bool { l.id == r.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    func entries(_ isolation: ConcurrencyLab.Isolation) -> [ConcurrencyLab.Entry] {
        steps.enumerated().map { i, step in
            ConcurrencyLab.Entry(id: i, side: step.side, sql: step.sql.replacingOccurrences(of: "{iso}", with: isolation.rawValue), note: step.note)
        }
    }

    static let begin = "BEGIN ISOLATION LEVEL {iso};"

    static let all: [ConcurrencyScenario] = [sale, lostUpdate, nonRepeatable, writeSkew, deadlock]

    static let sale = ConcurrencyScenario(
        id: "venda",
        title: "Venda do mesmo produto",
        summary: "Dois UPDATE disputam a mesma linha: o segundo espera o primeiro terminar.",
        watch: ConcurrencyWatch(table: "produtos", ids: [1], column: "estoque"),
        steps: [
            .a(begin),
            .b(begin),
            .a("UPDATE produtos SET estoque = estoque - 1\nWHERE id = 1;", "A vende uma unidade do Notebook Pro 14."),
            .b("UPDATE produtos SET estoque = estoque - 1\nWHERE id = 1;", "B tenta vender outra unidade do mesmo produto."),
            .a("COMMIT;"),
            .b("COMMIT;"),
            .a("SELECT id, nome, estoque FROM produtos\nWHERE id = 1;", "Quanto sobrou depois das duas vendas?"),
        ],
        explanation: """
        <p>Duas sessões vendem uma unidade do mesmo produto ao mesmo tempo: o Notebook Pro 14 (<code>id = 1</code>), com 12 unidades em estoque. Quando dois <code>UPDATE</code> disputam a mesma linha, o segundo espera.</p>
        <p>O <code>UPDATE</code> de A não sobrescreve nada. Ele grava uma versão nova da tupla e marca a antiga com o seu xid em <code>xmax</code>. Enquanto A não confirma, B continua enxergando a versão antiga, mas não pode alterá-la: fica esperando o lock da linha.</p>
        """,
        outcomes: [
            .readCommitted: "B acorda depois do COMMIT de A, relê a linha já confirmada e aplica a conta sobre o valor novo: o estoque termina em 10 e nenhuma venda se perde.",
            .repeatableRead: "B também espera, mas ao ser liberada falha com o erro 40001: a linha mudou depois do início da sua foto. A aplicação precisa repetir a transação, e o estoque termina em 11.",
            .serializable: "Mesmo desfecho de REPEATABLE READ: B espera e recebe 40001 (could not serialize access due to concurrent update).",
        ],
        chapter: ("c20", "Locks")
    )

    static let lostUpdate = ConcurrencyScenario(
        id: "atualizacao-perdida",
        title: "Atualização perdida",
        summary: "Ler, calcular fora do banco e gravar o número pronto: uma das vendas some.",
        watch: ConcurrencyWatch(table: "produtos", ids: [1], column: "estoque"),
        steps: [
            .a(begin),
            .b(begin),
            .a("SELECT estoque FROM produtos WHERE id = 1;", "A lê o estoque para fazer a conta na aplicação."),
            .b("SELECT estoque FROM produtos WHERE id = 1;", "B lê o mesmo valor."),
            .a("UPDATE produtos SET estoque = :lido - 1\nWHERE id = 1;", ":lido é o valor que A leu."),
            .b("UPDATE produtos SET estoque = :lido - 1\nWHERE id = 1;", ":lido é o valor que B leu."),
            .a("COMMIT;"),
            .b("COMMIT;"),
            .a("SELECT id, nome, estoque FROM produtos\nWHERE id = 1;", "Duas vendas: o estoque deveria ser 10."),
        ],
        explanation: """
        <p>Agora a aplicação lê o estoque, faz a conta do lado de fora e grava o número pronto: o padrão ler, calcular e gravar. As duas sessões leem 12 e as duas querem gravar 11.</p>
        <p>O <code>:lido</code> do <code>UPDATE</code> é trocado pelo valor que a própria sessão leu no passo anterior, como uma aplicação faria com a variável dela.</p>
        <p>A correção não depende do isolamento: faça a conta no banco (<code>estoque = estoque - 1</code>) ou leia com <code>SELECT … FOR UPDATE</code>, que trava a linha já na leitura.</p>
        """,
        outcomes: [
            .readCommitted: "B espera o lock, mas ao ser liberada grava o 11 que calculou: a venda de A se perde. O estoque termina em 11 depois de duas vendas.",
            .repeatableRead: "B espera e falha com 40001, porque a linha que ela quer alterar mudou depois da sua foto. Nenhuma venda se perde, mas a aplicação precisa repetir a transação.",
            .serializable: "Como em REPEATABLE READ: B recebe 40001 e a venda de A fica intacta.",
        ],
        chapter: ("c18", "ACID e níveis de isolamento")
    )

    static let nonRepeatable = ConcurrencyScenario(
        id: "leitura-nao-repetivel",
        title: "Leitura não repetível",
        summary: "A mesma consulta, na mesma transação, devolve outro valor.",
        watch: ConcurrencyWatch(table: "produtos", ids: [1], column: "estoque"),
        steps: [
            .a(begin),
            .a("SELECT estoque FROM produtos WHERE id = 1;", "Primeira leitura de A."),
            .b("UPDATE produtos SET estoque = estoque + 5\nWHERE id = 1;", "Chega uma reposição. Sem BEGIN, o UPDATE de B confirma sozinho."),
            .a("SELECT estoque FROM produtos WHERE id = 1;", "Segunda leitura, na mesma transação."),
            .a("COMMIT;"),
            .a("SELECT estoque FROM produtos WHERE id = 1;", "Fora da transação, A vê o que está confirmado."),
        ],
        explanation: """
        <p>A lê o estoque duas vezes dentro da mesma transação. Entre as duas leituras, B registra uma reposição de 5 unidades e confirma.</p>
        <p>O que muda de um nível para o outro é quando a foto (o snapshot) é tirada: a cada comando, em READ COMMITTED, ou uma vez só, no primeiro comando da transação, nos outros dois níveis.</p>
        """,
        outcomes: [
            .readCommitted: "Cada comando enxerga o que estava confirmado quando ele começou: a segunda leitura de A vê 17. A mesma consulta devolve outro valor dentro da transação.",
            .repeatableRead: "A foto de A é tirada na primeira leitura e vale até o fim: a segunda leitura ainda vê 12, mesmo com a reposição de B já confirmada.",
            .serializable: "Como em REPEATABLE READ, A continua vendo 12. Só leituras de um lado não formam conflito de serialização.",
        ],
        chapter: ("c19", "MVCC")
    )

    static let writeSkew = ConcurrencyScenario(
        id: "write-skew",
        title: "Write skew",
        summary: "Cada sessão confere a regra, altera uma linha diferente e a regra quebra.",
        watch: ConcurrencyWatch(table: "produtos", ids: [19, 20], column: "ativo", kind: .boolean),
        steps: [
            .a(begin),
            .b(begin),
            .a("SELECT count(*) FROM produtos\nWHERE categoria_id = 10 AND ativo;", "Regra: a categoria Escritório precisa de um produto ativo."),
            .b("SELECT count(*) FROM produtos\nWHERE categoria_id = 10 AND ativo;", "B confere a mesma regra."),
            .a("UPDATE produtos SET ativo = false\nWHERE id = 19;", "Há 2 ativos: A tira a cadeira de linha."),
            .b("UPDATE produtos SET ativo = false\nWHERE id = 20;", "Há 2 ativos: B tira a mesa de linha."),
            .a("COMMIT;"),
            .b("COMMIT;"),
            .a("SELECT count(*) FROM produtos\nWHERE categoria_id = 10 AND ativo;", "Quantos produtos ativos sobraram?"),
        ],
        explanation: """
        <p>A loja tem uma regra que nenhuma constraint garante: toda categoria precisa de pelo menos um produto ativo. Escritório tem dois, a cadeira (<code>id = 19</code>) e a mesa (<code>id = 20</code>).</p>
        <p>Cada sessão conta os ativos, vê 2 e desativa um produto diferente. Como as linhas alteradas são outras, não há lock para disputar: nenhuma sessão espera.</p>
        """,
        outcomes: [
            .readCommitted: "As duas contam 2, cada uma desativa um produto e as duas confirmam: a categoria fica sem nenhum produto à venda.",
            .repeatableRead: "Mesmo resultado: cada sessão enxerga a sua foto, onde a outra ainda não desativou nada. REPEATABLE READ não impede write skew.",
            .serializable: "O PostgreSQL percebe que cada transação leu o que a outra escreveu, um ciclo de dependências, e aborta a segunda com 40001 (no UPDATE ou no COMMIT). Sobra um produto ativo.",
        ],
        chapter: ("c18", "ACID e níveis de isolamento")
    )

    static let deadlock = ConcurrencyScenario(
        id: "deadlock",
        title: "Deadlock",
        summary: "Cada sessão segura uma linha e pede a da outra.",
        watch: ConcurrencyWatch(table: "produtos", ids: [1, 2], column: "estoque"),
        steps: [
            .a(begin),
            .b(begin),
            .a("UPDATE produtos SET estoque = estoque - 1\nWHERE id = 1;", "A trava o produto 1."),
            .b("UPDATE produtos SET estoque = estoque - 1\nWHERE id = 2;", "B trava o produto 2."),
            .a("UPDATE produtos SET estoque = estoque - 1\nWHERE id = 2;", "A pede o produto 2 e espera B."),
            .b("UPDATE produtos SET estoque = estoque - 1\nWHERE id = 1;", "B pede o produto 1 e espera A: ninguém avança."),
            .a("ROLLBACK;"),
            .b("ROLLBACK;"),
        ],
        explanation: """
        <p>Cada sessão trava uma linha e depois pede a linha que a outra segura. Nenhuma das duas pode avançar: é um ciclo de espera.</p>
        <p>Quem estiver esperando há <code>deadlock_timeout</code> (1 s) roda o detector, encontra o ciclo e é abortada com o erro 40P01. A outra recebe o lock e segue.</p>
        <p>A prevenção é a ordem: se todas as transações travam as linhas na mesma sequência (por id, por exemplo), o ciclo não se forma.</p>
        """,
        outcomes: [
            .readCommitted: "Uma das sessões recebe 40P01 (deadlock detected) e a transação dela é desfeita; a outra conclui o UPDATE.",
            .repeatableRead: "O isolamento não muda nada aqui: os locks de linha são os mesmos em todos os níveis. Uma das duas recebe 40P01.",
            .serializable: "Também termina em 40P01. SERIALIZABLE evita anomalias de leitura, não ciclos de lock.",
        ],
        chapter: ("c20", "Locks")
    )
}
