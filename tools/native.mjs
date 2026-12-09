// O guia de origem foi escrito para rodar no PGlite (PostgreSQL em WebAssembly, um backend só,
// dentro da aba do navegador). O app sobe um PostgreSQL 18 de verdade, e nesses trechos o texto
// original afirmava coisas que aqui são falsas: backend_type, fsync, lz4, timeouts, extensões,
// processos de fundo. Cada par troca o trecho original pelo que vale no app; os fatos foram
// conferidos no servidor do app (18.7 do Homebrew). O HTML de origem fica como é.
//
// `find` precisa aparecer exatamente `times` vezes (1 se omitido): se o HTML de origem mudar, o
// extrator para em vez de deixar uma adaptação para trás.

export const adaptations = [
  // ---- "<setup>" era o nome do elemento do artefato; aqui é só o setup do capítulo ----
  { find: '<code>&lt;setup&gt;</code>', replace: 'setup', times: 9 },

  // ---- c03: COPY ----
  {
    find: 'Este banco roda no navegador e não tem acesso a arquivos, por isso os exemplos abaixo não são executáveis.',
    replace: 'Os exemplos abaixo ficam só para leitura: dependem de um arquivo no disco ou de um cliente, como o <code>psql</code>, que mande as linhas por <code>STDIN</code>.',
  },

  // ---- c07 e c12: recursão sem fim ----
  {
    find: '(o <code>statement_timeout</code> do seu servidor de produção é a última linha de defesa; aqui no navegador não há nenhuma, e a aba travaria)',
    replace: '(o <code>statement_timeout</code> do seu servidor de produção é a última linha de defesa; os exemplos daqui rodam sem ele, e você teria de parar a consulta com Interromper, ⌘.)',
  },
  {
    find: 'E não experimente aqui sem ela: o PGlite roda dentro da aba, não tem <code>statement_timeout</code> efetivo, e a página travaria.',
    replace: 'Se experimentar aqui sem ela, a consulta só para quando você a interromper (⌘.): os exemplos rodam sem <code>statement_timeout</code>.',
  },
  {
    find: '(no PGlite não há <code>statement_timeout</code> efetivo; num servidor, ela consumiria memória até alguém cancelar)',
    replace: '(sem um <code>statement_timeout</code>, ela consome memória e disco até alguém cancelar)',
  },

  // ---- c12: money e lc_monetary ----
  {
    find: '(neste banco, <code>C</code>, que mostra <code>$</code>)',
    replace: '(neste banco, <code>en_US.UTF-8</code>, que mostra <code>$</code> e separa os milhares com vírgula)',
  },

  // ---- c14: bloom e estatísticas cumulativas ----
  { find: '(do contrib, não disponível neste PGlite)', replace: '(do contrib; vem com o PostgreSQL, mas não está criada no banco loja)' },
  {
    find: '<code>pg_stat_xact_user_tables</code> mostra os contadores ainda não consolidados nas estatísticas cumulativas, o que inclui a transação atual. Num servidor normal eles são consolidados ao fim de cada transação (no máximo uma vez por segundo); no PGlite essa consolidação é preguiçosa e os números podem carregar resíduos de exemplos anteriores, por isso o exemplo mede a <em>diferença</em> antes e depois de cada <code>UPDATE</code>.',
    replace: '<code>pg_stat_xact_user_tables</code> mostra os contadores da transação atual, que ainda não foram consolidados nas estatísticas cumulativas (isso acontece ao fim de cada transação, no máximo uma vez por segundo). O exemplo mede a <em>diferença</em> antes e depois de cada <code>UPDATE</code>.',
  },
  {
    find: ' Neste PGlite, as estatísticas cumulativas são atualizadas de forma preguiçosa; os números acima podem variar conforme você roda os exemplos.',
    replace: ' Aqui os contadores vêm desde a criação do banco loja, e cada exemplo que você roda soma neles: os números acima variam.',
  },

  // ---- c15: EXPLAIN (SETTINGS), amostragem, limitações do ambiente ----
  {
    find: 'ela mostra <code>max_parallel_workers = \'0\'</code> e <code>max_parallel_workers_per_gather = \'0\'</code>: o PGlite desliga paralelismo (veja a seção 9)',
    replace: 'ela mostra <code>jit = \'off\'</code>, <code>max_parallel_workers = \'0\'</code> e <code>max_parallel_workers_per_gather = \'0\'</code>: o app sobe o servidor sem JIT e sem paralelismo, para os planos saírem como os do texto (veja a seção 9)',
  },
  { find: 'e os números que você vê neste capítulo variam um pouco de navegador para navegador', replace: 'e os números que você vê neste capítulo variam um pouco de uma instalação para outra' },
  { find: '(e no PGlite dependem do seu navegador)', replace: '(e dependem da sua máquina)' },
  { find: 'Limitações do PGlite (e o que muda num servidor de verdade)', replace: 'O que o app desliga (e o que muda num servidor de produção)' },
  {
    find: '<li><strong>Sem JIT.</strong> O parâmetro <code>jit</code> existe, mas não há provedor LLVM.',
    replace: '<li><strong>Sem JIT.</strong> O app sobe o servidor com <code>jit = off</code> (e o PostgreSQL do Homebrew nem traz o provedor LLVM).',
  },
  {
    find: '<li><strong>I/O em memória.</strong> O “disco” do PGlite é memória do navegador. <code>shared read</code> ainda significa “não estava no <code>shared_buffers</code>”, mas o tempo de uma leitura é minúsculo; num servidor, a diferença entre <code>hit</code> e <code>read</code> é a diferença entre nanossegundos e milissegundos.',
    replace: '<li><strong>Tudo cabe no cache.</strong> O banco loja tem poucos megabytes. <code>shared read</code> ainda significa “não estava no <code>shared_buffers</code>”, mas a página quase sempre vem do cache do sistema operacional, em microssegundos; num servidor com mais dados que memória, a diferença entre <code>hit</code> e <code>read</code> é a diferença entre nanossegundos e milissegundos.',
  },
  {
    find: '<li><strong>Uma conexão, sem autovacuum ativo e estatísticas cumulativas preguiçosas.</strong>',
    replace: '<li><strong>Uma pessoa só, e sem autovacuum.</strong> O app sobe o servidor com <code>autovacuum = off</code>, para as estatísticas só mudarem quando um exemplo pede.',
  },

  // ---- c16: keyset e pg_stat_statements ----
  { find: 'O relógio do navegador tem resolução de milissegundos e os números variam com a máquina; a forma da curva, não.', replace: 'Os números variam com a máquina; a forma da curva, não.' },
  { find: '<span class="callout-name">Não existe no PGlite</span>', replace: '<span class="callout-name">Não está carregada aqui</span>' },
  {
    find: 'no início do servidor, e o PGlite não permite isso. Os exemplos abaixo são para o seu PostgreSQL de produção.',
    replace: 'no início do servidor, e o app sobe o dele sem ela. Os exemplos abaixo são para o seu PostgreSQL de produção.',
  },

  // ---- c17: DETACH CONCURRENTLY e Citus ----
  { find: '(o PGlite recusa com <code>25001</code> aqui, pelo mesmo motivo)', replace: '(o servidor recusa com <code>25001</code>)' },
  { find: 'Não roda no PGlite; os comandos abaixo são para um cluster de verdade.', replace: 'Não está instalado aqui; os comandos abaixo são para um cluster de verdade.' },

  // ---- c18: a tag do COMMIT abortado e a durabilidade ----
  {
    find: 'o servidor responde com a tag <code>ROLLBACK</code> (o painel desta página rotula cada resultado pelo comando enviado, por isso mostra <code>COMMIT</code>; num servidor real, o <code>psql</code> e os drivers recebem <code>ROLLBACK</code>)',
    replace: 'o servidor responde com a tag <code>ROLLBACK</code>, que é o que o resultado mostra (e o que o <code>psql</code> e os drivers recebem)',
  },
  { find: '<span class="callout-name">Este banco não é durável</span>', replace: '<span class="callout-name">fsync = off não é uma opção</span>' },
  {
    find: 'O PostgreSQL desta página roda no navegador e vem com <code>fsync = off</code>: não há disco de verdade para proteger. Num servidor, <code>fsync = off</code> é uma das poucas configurações',
    replace: 'O servidor do app roda com <code>fsync = on</code>, o padrão. <code>fsync = off</code> é uma das poucas configurações',
  },

  // ---- c19: autovacuum ----
  {
    find: 'O PostgreSQL desta página roda como um único processo (<code>backend_type = \'standalone backend\'</code> em <code>pg_stat_activity</code>): não há launcher nem workers, então o autovacuum nunca roda, mesmo com <code>autovacuum = on</code>. Todo <code>VACUUM</code> que você vê neste capítulo foi pedido explicitamente. Num servidor, a coluna <code>last_autovacuum</code> mostraria quando ele passou por cada tabela.',
    replace: 'O app sobe o servidor com <code>autovacuum = off</code>: o launcher não existe, e tuplas mortas, estatísticas e visibility map só mudam quando um exemplo pede. Todo <code>VACUUM</code> que você vê neste capítulo foi pedido explicitamente. Num servidor com o padrão (<code>on</code>), a coluna <code>last_autovacuum</code> mostraria quando ele passou por cada tabela.',
  },

  // ---- c21: processos, protocolo, GEQO, JIT, pg_stat_activity ----
  { find: '<span class="callout-name">O PGlite é um backend sozinho</span>', replace: '<span class="callout-name">Um processo para a sua conexão</span>' },
  {
    find: 'Repare no <code>backend_type</code>: <code>standalone backend</code>. O PGlite compila o PostgreSQL em WebAssembly e roda no <em>modo single-user</em>, o mesmo do <code>postgres --single</code> usado para recuperação de emergência. Não há postmaster, nem checkpointer, nem autovacuum, nem walwriter: o seu processo é o banco inteiro. Todo o pipeline de parser a executor é idêntico ao de um servidor; o que muda é que tarefas de fundo só acontecem quando você pede (um <code>CHECKPOINT</code>, um <code>VACUUM</code>).',
    replace: 'Repare no <code>backend_type</code>: <code>client backend</code>. O postmaster do servidor que o app sobe criou esse processo só para a conexão dos exemplos. Tire o <code>WHERE</code> e veja os vizinhos: checkpointer, background writer, walwriter, os io workers (novos no PostgreSQL 18) e o logical replication launcher. Falta o autovacuum launcher, porque o app sobe o servidor com <code>autovacuum = off</code>. Existe ainda um <em>modo single-user</em> (<code>postgres --single</code>), sem postmaster nem processos de fundo, usado para recuperação de emergência; nele o <code>backend_type</code> seria <code>standalone backend</code>.',
  },
  {
    find: 'O PGlite executa os exemplos desta página pelo protocolo simples, então <code>$1</code> solto não significa nada para ele:',
    replace: 'O app manda os exemplos pelo protocolo simples, então <code>$1</code> solto não significa nada para o servidor:',
  },
  {
    find: 'Na máquina em que este capítulo foi escrito: cerca de 3 ms',
    replace: 'No ambiente em que este capítulo foi escrito (um PostgreSQL compilado para WebAssembly, mais lento que o do app): cerca de 3 ms',
  },
  { find: 'e com 14 o PGlite ficou sem memória', replace: 'e com 14 faltou memória' },
  { find: '(num servidor com JIT, um backend LLVM pode compilar isso para código nativo; o PGlite não tem JIT)', replace: '(num servidor com JIT, um backend LLVM pode compilar isso para código nativo; o app roda com <code>jit = off</code>)' },
  {
    find: 'Com uma conexão só, a sua sessão aparece sempre como <code>active</code> (você está consultando).',
    replace: 'Vista por ela mesma, a sua sessão aparece sempre como <code>active</code> (é ela que está consultando).',
  },

  // ---- c22: arquivos, lz4, I/O, WAL ----
  {
    find: 'O PGlite guarda os arquivos num sistema de arquivos virtual, mas o layout é idêntico, e as funções de administração conseguem listá-lo:',
    replace: 'O diretório de dados do app fica em <code>~/Library/Application Support/SQLaFundo/pgdata</code> (confira com <code>SHOW data_directory</code>), e as funções de administração conseguem listá-lo:',
  },
  {
    find: '<div class="x-example" id="c22-x20" data-mode="rollback" data-expect-error="0A000"><div class="x-title">Este PGlite só tem pglz</div><pre class="x-src">ALTER TABLE docs ALTER COLUMN corpo SET COMPRESSION lz4;</pre></div>',
    replace: '<div class="x-example" id="c22-x20" data-mode="rollback"><div class="x-title">Trocar a compressão da coluna para lz4</div><pre class="x-src">ALTER TABLE docs ALTER COLUMN corpo SET COMPRESSION lz4;\nINSERT INTO docs VALUES (8, \'repetitivo 10 KB, lz4\', repeat(\'abcdefghij\', 1000));\nSELECT id, octet_length(corpo), pg_column_size(corpo), pg_column_compression(corpo)\nFROM docs WHERE id IN (3, 8);</pre></div>',
  },
  {
    find: 'O <code>lz4</code> depende de o servidor ter sido compilado com <code>--with-lz4</code>, o que os pacotes das distribuições fazem, mas este build do PGlite não. Em servidores, <code>lz4</code> costuma',
    replace: 'O <code>lz4</code> depende de o servidor ter sido compilado com <code>--with-lz4</code>, o que os pacotes das distribuições fazem (o do Homebrew, que o app usa, também); sem ele, o comando falha com <code>0A000</code>. Como no <code>STORAGE</code>, a troca só vale para valores gravados depois: a linha 3 continua em <code>pglz</code>. O <code>lz4</code> costuma',
  },
  { find: ' No PGlite, o “disco” é um sistema de arquivos em memória.', replace: '' },
  {
    find: '(<code>bytes_em_risco</code> maior que zero; o PGlite não tem walwriter, então ele só vai para o disco no próximo flush)',
    replace: '(<code>bytes_em_risco</code> maior que zero; o walwriter grava esse resto em até três vezes o <code>wal_writer_delay</code>, 200 ms por padrão)',
  },
  {
    find: 'E repare em <code>fsync = off</code>: o PGlite desliga o <code>fsync</code> porque roda em memória. Num servidor, <code>fsync = off</code> transforma qualquer queda de energia em corrupção potencial; nunca use em produção.',
    replace: 'E repare em <code>fsync = on</code>: com <code>off</code>, qualquer queda de energia vira corrupção potencial; nunca use em produção. <code>data_checksums</code> aparece ligado porque, desde o PostgreSQL 18, o <code>initdb</code> cria o cluster com checksums por padrão.',
  },

  // ---- c23 ----
  {
    find: 'No PGlite tudo está em memória e o tempo engana; num servidor real, cada página fora do cache é uma leitura de disco',
    replace: 'Com tabelas deste tamanho tudo cabe no cache e o tempo engana; num banco maior que a memória, cada página fora do cache é uma leitura de disco',
  },
  { find: 'O PGlite não tem <code>pgstattuple</code>, mas você acabou de ver a alternativa', replace: 'O banco loja não tem a extensão <code>pgstattuple</code> criada, mas você acabou de ver a alternativa' },

  // ---- c24: JIT ----
  {
    find: 'O parâmetro <code>jit</code> está ligado, mas o PGlite não tem o provedor LLVM compilado: <code>pg_jit_available()</code> devolve falso e nenhum plano daqui mostra JIT.',
    replace: 'O app sobe o servidor com <code>jit = off</code>, e o PostgreSQL do Homebrew não traz o provedor LLVM: <code>pg_jit_available()</code> devolve falso e nenhum plano daqui mostra JIT.',
  },
  { find: 'acima de <code>jit_above_cost</code>; o PGlite não tem LLVM.', replace: 'acima de <code>jit_above_cost</code>; o app roda com <code>jit = off</code>.' },

  // ---- c33: catálogo ----
  { find: 'Inteiro little-endian (este PGlite roda em WebAssembly, que é little-endian, como x86 e ARM).', replace: 'Inteiro little-endian (x86 e ARM, onde o app roda, são little-endian).' },
  { find: '# O mesmo, de verdade (fora do PGlite). -s: só o esquema; -t: só esta tabela.', replace: '# O mesmo com o pg_dump de verdade. -s: só o esquema; -t: só esta tabela.' },
  {
    find: '(desligado por padrão; neste PGlite ele está ligado, confira com <code>SHOW allow_system_table_mods</code>)',
    replace: '(desligado por padrão, e aqui também: confira com <code>SHOW allow_system_table_mods</code>)',
  },

  // ---- c25: funções e triggers ----
  { find: 'O editor desta página divide os comandos por <code>;</code>, então o exemplo abaixo fica estático:', replace: 'O exemplo abaixo fica só para leitura:' },
  {
    find: 'Num PostgreSQL normal, a recursão infinita termina com <code>54001</code> (<em>stack depth limit exceeded</em>); <strong>não rode isso nesta página</strong>, porque no PGlite o estouro de pilha derruba o banco do navegador:',
    replace: 'A recursão infinita termina com <code>54001</code> (<em>stack depth limit exceeded</em>):',
  },
  { find: '<figcaption>PostgreSQL (não rode aqui)</figcaption><pre><code data-lang="postgresql (não rode aqui)">', replace: '<figcaption>PostgreSQL</figcaption><pre><code data-lang="postgresql">' },
  { find: 'Este PGlite os executa; o exemplo cria um dentro da transação revertida:', replace: 'O exemplo cria um dentro da transação revertida:' },

  // ---- c26, c27, c30: extensões ----
  { find: '-- pg_cron roda no servidor; não existe neste PGlite', replace: '-- pg_cron é uma extensão à parte; não está instalada aqui' },
  { find: '<span class="callout-name">SET ROLE nesta página</span>', replace: '<span class="callout-name">SET ROLE nos exemplos</span>' },
  {
    find: ' Não use <code>SET SESSION AUTHORIZATION</code> aqui: no PGlite ele não é desfeito pelo <code>ROLLBACK</code> e prende a sessão numa role sem privilégios (se acontecer, reinicie o banco da página).',
    replace: ' <code>SET SESSION AUTHORIZATION</code> também é desfeito pelo <code>ROLLBACK</code>, mas troca a role de sessão, e é contra ela que o <code>SET ROLE</code> seguinte é conferido.',
  },
  { find: 'uma fração de segundo numa CPU de navegador, rodando WebAssembly.', replace: 'uma fração de segundo numa CPU comum.' },
  { find: 'a extensão <code>pgcrypto</code> oferece bcrypt; ela não existe neste PGlite:', replace: 'a extensão <code>pgcrypto</code> oferece bcrypt; ela vem com o PostgreSQL, mas não está criada no banco loja:' },
  { find: '-- pg_stat_statements (extensão; não disponível no PGlite)', replace: '-- pg_stat_statements (extensão; precisa de shared_preload_libraries)' },

  // ---- c28: locks e timeouts ----
  {
    find: 'O PGlite tem uma conexão só, então a fila de locks não pode acontecer aqui. O laboratório abaixo foi gravado num PostgreSQL 18 real com três sessões.',
    replace: 'Um exemplo roda numa conexão só, então a fila de locks não aparece nele. O laboratório abaixo foi gravado num PostgreSQL 18 com três sessões.',
  },
  {
    find: 'No PGlite deste guia os timeouts aceitam <code>SET</code> mas não disparam (não há outra sessão nem relógio de interrupção). Os labs, gravados num servidor real, mostram o comportamento de verdade.',
    replace: 'Num exemplo, sozinho na sua conexão, o <code>lock_timeout</code> não tem por quem esperar. Os labs, gravados com várias sessões, mostram os timeouts disparando.',
  },
  {
    find: 'Esta consulta roda aqui (devolve uma linha só, a sua própria sessão, que no PGlite aparece como <code>standalone backend</code>), mas é a mesma que você usaria em produção,',
    replace: 'Esta consulta roda aqui (devolve só as poucas conexões do próprio app) e é a mesma que você usaria em produção,',
  },

  // ---- c29: réplicas ----
  { find: 'No PGlite não há outra instância, então fica em <code>&lt;sql-static&gt;</code>:', replace: 'Aqui não há outra instância, então os comandos ficam só para leitura:' },
  { find: 'O PGlite roda com <code>wal_level = replica</code>, então não decodifica nada', replace: 'O servidor do app roda com <code>wal_level = replica</code> (o padrão), então não decodifica nada' },

  // ---- c30: timeouts por role ----
  {
    find: 'No PGlite deste guia os timeouts não disparam; num servidor real, a query que passa de 5 s falha com',
    replace: 'Numa conexão como <code>app_web</code>, a query que passa de 5 s falha com',
  },
];

export function adapt(html) {
  for (const { find, replace, times = 1 } of adaptations) {
    const found = html.split(find).length - 1;
    if (found !== times) throw new Error(`adaptação: esperava ${times} ocorrência(s), achei ${found}: ${find.slice(0, 90)}`);
    html = html.replaceAll(find, () => replace);
  }
  return html;
}
