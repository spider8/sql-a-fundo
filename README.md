<p align="center"><img src="docs/icon.png" width="160" alt="Ícone do SQL a fundo"></p>

<h1 align="center">SQL a fundo</h1>

<p align="center"><em>da consulta ao disco</em></p>

<p align="center">
Um curso de SQL que roda num PostgreSQL de verdade, num app nativo para macOS.<br>
Cada exemplo do texto executa no banco, cada exercício é corrigido por testes e os
laboratórios mostram o planner e as transações por dentro.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-26%2B-black?logo=apple" alt="macOS 26+">
  <img src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white" alt="Swift 6">
  <img src="https://img.shields.io/badge/SwiftUI-Liquid%20Glass-0A84FF" alt="SwiftUI">
  <img src="https://img.shields.io/badge/PostgreSQL-18-4169E1?logo=postgresql&logoColor=white" alt="PostgreSQL 18">
</p>

![Tela de boas-vindas](docs/screenshots/boas-vindas.png)

## O que tem dentro

- **Guia completo:** 33 capítulos em 8 partes, do modelo relacional ao storage, MVCC e OLAP. São 356 seções com exemplos executáveis, exercícios no meio do texto, perguntas e figuras.
- **34 exercícios** em 4 módulos, corrigidos por testes automáticos. Quando um teste falha, o app mostra lado a lado o resultado esperado e o obtido.
- **Editor de consultas** ligado ao banco `loja`, com histórico e o esquema sempre à mão.
- **Plano de execução:** o `EXPLAIN ANALYZE` desenhado como árvore, com índices e parâmetros do planner que você liga e desliga.
- **Lab de concorrência:** duas sessões reais disputando as mesmas linhas, com locks detectados ao vivo.
- **Esquema da loja:** tabelas, colunas, índices e constraints lidos do catálogo, mais um diagrama.

Todo o conteúdo está em português.

## Capítulos

O texto é escrito para ser lido, não só consultado. Os títulos usam a fonte do sistema, e o corpo usa serifa numa coluna estreita de leitura. Os blocos de código, as figuras e as tabelas ocupam a largura toda.

![Capítulo 1, Modelo relacional](docs/screenshots/capitulo.png)

O painel da direita mostra as seções do capítulo e os exercícios que acompanham o texto. Cada exemplo tem os botões **Executar** e **Explicar plano**. Por padrão ele roda dentro de uma transação desfeita ao final, então nada que você testar estraga o banco. Os capítulos que precisam de tabelas próprias rodam no próprio schema, com a `loja` logo atrás no `search_path`.

| Parte | Capítulos |
| --- | --- |
| Fundamentos | Modelo relacional, DDL, DML, a ordem lógica de execução |
| Consultas avançadas | JOINs, agregação, subqueries e CTEs, window functions, operações de conjunto, JSONB, arrays, busca textual e ranges |
| Modelagem | Normalização, padrões de modelagem, antipatterns |
| Performance | Índices, o planner e o EXPLAIN, otimização prática, particionamento e sharding |
| Concorrência e transações | ACID e níveis de isolamento, MVCC, locks |
| Internals de um SGBD | O caminho de uma query, storage (páginas, heap, TOAST, WAL), B+tree, LSM e colunar, algoritmos de join, o catálogo do sistema |
| Programabilidade e operação | Funções, procedures e triggers, views, segurança, migrations sem downtime, replicação e backup, SQL na aplicação |
| Ecossistema | Dialetos (PostgreSQL, MySQL, SQLite, SQL Server), o mundo analítico (OLAP) |

## Exercícios

Cada exercício traz o enunciado, as colunas esperadas, até três dicas e a solução. **⌘↩** roda os testes. Cada teste começa de uma cópia nova do banco, feita a partir de um template, e compara o resultado da sua última consulta com o da solução.

![Exercício com um teste falhando](docs/screenshots/exercicio.png)

Quando um teste falha, o app explica por quê ("12 linhas; o esperado são 8") e mostra as duas tabelas lado a lado. A aba **Experimentar** roda o código livremente e mostra o plano.

## Editor de consultas

Um editor de SQL com destaque de sintaxe, ligado ao banco `loja`. Você escolhe entre desfazer tudo ao final ou gravar com `COMMIT`. O painel lista as tabelas com as colunas e as chaves, e guarda o histórico do que foi executado.

![Editor de consultas](docs/screenshots/editor.png)

## Plano de execução

O `EXPLAIN (ANALYZE, BUFFERS)` vira uma árvore lida de dentro para fora. Cada nó mostra as linhas estimadas e as reais e o tempo acumulado. No painel dá para desligar índices um a um e mexer em `work_mem`, `random_page_cost` e nos `enable_*` do planner, para ver o plano mudar. Tudo roda numa transação desfeita ao final.

![Plano de execução](docs/screenshots/plano.png)

## Lab de concorrência

Duas conexões reais ao Postgres executam um roteiro passo a passo: venda do mesmo produto, atualização perdida, leitura não repetível, write skew e deadlock. Cada roteiro roda nos três níveis de isolamento. Quando uma sessão trava, o app descobre quem segura o lock com `pg_blocking_pids` e mostra as versões da linha lidas com `pageinspect` (`xmin`, `xmax`, `ctid`). No modo **Livre** você escreve os comandos das duas sessões. Ao terminar, os valores originais são restaurados.

![Lab de concorrência com a sessão B esperando o lock](docs/screenshots/concorrencia.png)

## Esquema da loja

As 8 tabelas do banco de exemplo, lidas do catálogo: colunas, tipos, chaves, índices com o DDL, constraints e o tamanho em disco. Também há um diagrama das relações e o `SELECT` pronto para copiar.

![Esquema da loja](docs/screenshots/esquema.png)

## Como rodar

Requisitos: macOS 26 ou mais novo, Apple Silicon, Xcode 26 (ou o toolchain do Swift 6) e o PostgreSQL 18 do Homebrew.

```bash
brew install postgresql@18
```

```bash
git clone https://github.com/spider8/sql-a-fundo.git
```

```bash
cd sql-a-fundo && ./build.sh run
```

O `build.sh` compila em release e monta `build/SQL a fundo.app`. Com `run`, ele também abre o app. Dá para abrir direto numa tela, por exemplo `./build.sh run -route chapter:c15` ou `-route plan`, forçar a aparência com `-appearance light` e o tamanho da janela com `-window 1160x680` (o mínimo). `-test` abre a tela já em uso, com o progresso num arquivo temporário: `-route exercise:estoque-baixo -test solution` (ou `starter`, ou um arquivo `.sql`) roda os testes, `-route editor -test run` executa a consulta e `-route concurrency -test 4` anda quatro passos do roteiro.

Na primeira vez, o app cria um cluster próprio em `~/Library/Application Support/SQLaFundo`. O servidor escuta só num socket Unix, sem porta TCP, e não interfere em outro Postgres que você tenha instalado. Depois ele carrega o banco `loja` e as extensões, mostrando o progresso na barra. Ao fechar o app, o servidor é desligado.

O progresso (código de exercícios e exemplos, respostas, capítulos lidos) fica em `progresso.json`, na mesma pasta. Para começar de novo, o menu **SQL a fundo › Zerar o progresso…** apaga tudo depois de confirmar; o banco `loja` tem o seu próprio **Banco › Restaurar o banco loja…**.

### Testes

```bash
swift test
```

Os testes sobem um Postgres de verdade. Eles conferem a divisão de scripts em comandos, a comparação de resultados, erros e cancelamento. Também verificam que a solução de cada exercício passa em todos os testes, e que o código inicial, uma resposta que não faz nada e 86 respostas erradas plausíveis não passam. Os 1.451 exemplos do guia rodam um a um: sem erro, ou com o erro que o exemplo anuncia. Levam cerca de dois minutos e meio. Não abra o app enquanto eles rodam: os dois usam o mesmo servidor e o mesmo banco de correção.

## Como é feito

- **SwiftUI** com a linguagem visual do macOS 26: `NavigationSplitView`, painel lateral translúcido de altura inteira, botões em vidro (`.glass`, `GlassEffectContainer`) e barra de ferramentas transparente.
- **AppKit** onde o SwiftUI não chega: o editor de código (`NSTextView` com régua de linhas) e o material translúcido do painel.
- **Ícone** no formato do Icon Composer (`Icon/AppIcon.icon`): três fatias de vidro de um cilindro de banco, cada uma mais estreita e mais funda, da consulta ao disco. O `build.sh` o compila com `actool`.
- **libpq** chamada direto do Swift (`Sources/CLibPQ`), sem dependências externas.
- **SQLCore** é a parte testável: servidor, conexões, correção de exercícios e leitura do conteúdo.
- O conteúdo (guia, exercícios, laboratórios e banco) vem de dois artefatos HTML em `tools/sources/`. O `tools/extract.mjs` os converte nos JSON de `Resources/`:

  ```bash
  node tools/extract.mjs
  ```

  O guia de origem foi escrito para o PGlite, um PostgreSQL que roda dentro do navegador. O `tools/native.mjs` troca os trechos que no servidor do app seriam falsos (processos de fundo, `fsync`, `lz4`, extensões, timeouts), sem tocar no HTML.

```
Sources/
  CLibPQ/        módulo de sistema da libpq
  SQLCore/       Postgres, conexões, correção, modelos do conteúdo
  SQLAFundo/     o app: capítulos, exercícios e laboratórios
Resources/       guide.json, exercises.json, labs.json, database.json
Tests/           testes do SQLCore contra um Postgres real
tools/           extrator do conteúdo e os HTML de origem
Icon/            o ícone (.icon com as camadas em SVG) e o script que o compila
```

O `gotchas.md` registra as armadilhas encontradas no caminho, do SwiftUI ao Postgres.
