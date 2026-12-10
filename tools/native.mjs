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
    find: "Na máquina em que este capítulo foi escrito: cerca de 3 ms com 6 tabelas, perto de 200 ms com 9 e quase 300 ms com 10, contra uns 30 ms com GEQO para as mesmas 10.",
    replace: "No PostgreSQL do app, numa máquina recente: cerca de 1,5 ms com 6 tabelas, perto de 20 ms com 9 e quase 40 ms com 10, contra uns 5 ms com GEQO para as mesmas 10.",
  },
  { find: "Com 12 tabelas nesse formato e GEQO desligado, passou de 3 segundos só para planejar, e com 14 o PGlite ficou sem memória.", replace: "Cada tabela a mais nesse formato multiplica o tempo, e com 12 ou 14 o planejamento sozinho passa a custar mais que a maioria das consultas." },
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

// Erros de conteúdo do original, achados na leitura dos capítulos (dezembro de 2026). Cada fato
// foi conferido no servidor do app, no sqlite3 ou na documentação antes de entrar aqui.
export const corrections = [
  // ---- c04-e3: a reescrita com OR col IS NULL não é equivalente ----
  {
    find: "costuma ser reescrita como <code>col = $1</code> (mais <code>OR col IS NULL</code> quando o parâmetro pode ser nulo)",
    replace: "costuma ser reescrita como <code>col = $1</code> (ou <code>col = $1 OR (col IS NULL AND $1 IS NULL)</code> quando o parâmetro pode ser nulo)",
  },
  // ---- c05: o limite do hashed SubPlan inclui hash_mem_multiplier; FULL JOIN aceita mais que igualdade pura ----
  {
    find: "que só é usado se a tabela hash couber em <code>work_mem</code>; caso contrário",
    replace: "que só é usado se a tabela hash couber em <code>work_mem</code> × <code>hash_mem_multiplier</code>; caso contrário",
  },
  {
    find: "(vira SubPlan, quadrático se não couber em <code>work_mem</code>)",
    replace: "(vira SubPlan, quadrático se a tabela hash não couber na memória)",
  },
  {
    find: "<code>FULL JOIN</code> só aceita condições de igualdade (<code>0A000</code>).",
    replace: "<code>FULL JOIN</code> precisa de ao menos uma igualdade na condição; só com desigualdade, dá <code>0A000</code>.",
  },
  // ---- c06: conjunto vazio, regr_count e a ordenação dos percentis ----
  {
    find: "<strong>Sobre um conjunto vazio, todo agregado devolve <code>NULL</code>, exceto <code>count</code></strong>, que devolve 0.",
    replace: "<strong>Sobre um conjunto vazio, os agregados comuns devolvem <code>NULL</code>, exceto <code>count</code></strong>, que devolve 0 (<code>regr_count</code> também; os agregados hipotéticos da seção 9 têm regra própria).",
  },
  {
    find: "Sobre conjunto vazio, todo agregado devolve <code>NULL</code>, exceto <code>count</code> (0).",
    replace: "Sobre conjunto vazio, os agregados comuns devolvem <code>NULL</code>, exceto <code>count</code> (0).",
  },
  {
    find: "Os agregados <code>corr</code> e <code>regr_*</code> recebem e devolvem <code>double precision</code>;",
    replace: "Os agregados <code>corr</code> e <code>regr_*</code> recebem e devolvem <code>double precision</code> (menos <code>regr_count</code>, que devolve <code>bigint</code>);",
  },
  {
    find: "Passar um array de frações devolve um array de percentis, com uma única ordenação. Isso é bem mais barato do que cinco agregados separados, cada um ordenando os dados de novo.",
    replace: "Passar um array de frações devolve um array de percentis, com uma única ordenação e um agregado só. Cinco <code>percentile_disc</code> separados com o mesmo <code>ORDER BY</code> também dividem a ordenação (desde o PostgreSQL 11) e custam só um pouco mais; os dados são ordenados de novo quando a expressão de ordenação muda de um agregado para o outro.",
  },
  // ---- c25: PARALLEL UNSAFE e RESTRICTED são categorias diferentes ----
  {
    find: "as que escrevem, usam sequences, cursores ou estado de sessão ficam <code>UNSAFE</code>.",
    replace: "as que escrevem, mexem na transação ou usam sequences ficam <code>UNSAFE</code>; as que usam cursores, tabelas temporárias ou outro estado da sessão ficam <code>RESTRICTED</code>: a consulta ainda pode ser paralela, mas a função só roda no processo líder.",
  },
  // ---- c28: IF EXISTS não olha se o índice é válido; o CIC só espera quem segura snapshot ou lock ----
  {
    find: "-- remove um resto inválido de tentativa anterior (DROP de índice válido não acontece por causa do IF)",
    replace: "-- remove o índice se ele já existir, válido ou não: aqui só pode ser resto de tentativa anterior",
  },
  {
    find: "Uma sessão <em>idle in transaction</em> esquecida faz um CIC ficar parado indefinidamente (sem bloquear ninguém, mas sem terminar).",
    replace: "Uma transação esquecida que ainda segura um snapshot (<code>REPEATABLE READ</code>, cursor aberto, consulta longa), ou que escreveu nesta tabela e não terminou, faz um CIC ficar parado indefinidamente (sem bloquear ninguém, mas sem terminar).",
  },
  {
    find: "Uma única sessão esquecida aberta, mesmo que nunca tenha tocado a tabela, segura o CIC.",
    replace: "Uma única transação esquecida aberta com um snapshot antigo, mesmo que nunca tenha tocado a tabela, segura o CIC.",
  },
  // ---- c30: o capítulo de migrations é o 29; as contas do exercício ----
  {
    find: "E a regra que liga este capítulo ao 28:",
    replace: "E a regra que liga este capítulo ao 29:",
  },
  {
    find: "aqui, todas as contas consultadas são minúsculas, os planos custom são baratíssimos",
    replace: "aqui, nenhuma das contas consultadas passa de algumas dezenas de linhas (várias nem têm lançamentos), os planos custom são baratíssimos",
  },
  // ---- c31: padrão SQL, versões, SQLite, MySQL, JSON e OUTPUT do SQL Server ----
  {
    find: "revisado em 1992, 1999, 2003, 2011, 2016 e 2023",
    replace: "revisado em 1992, 1999, 2003, 2006, 2008, 2011, 2016 e 2023",
  },
  {
    find: "<strong>SQLite 3.4x</strong>",
    replace: "<strong>SQLite 3.5x</strong>",
  },
  {
    find: "<th>SQLite 3.4x</th>",
    replace: "<th>SQLite 3.5x</th>",
  },
  {
    find: "(inteiro para inteiro maior, inteiro para numérico e ponto flutuante, data para timestamp) ou vão de tipos de texto entre si.",
    replace: "(inteiro para inteiro maior, inteiro para numérico e ponto flutuante, data para timestamp), vão de tipos de texto entre si, ou levam a <code>oid</code> e aos tipos <code>reg*</code>, que são identificadores de objeto.",
  },
  {
    find: "os mesmos três INSERTs falham (erros 1406, 1366 e 1264)",
    replace: "os mesmos três INSERTs falham (erros 1406, 1265 e 1264)",
  },
  {
    find: "-- 1366 Incorrect integer value: '3O' for column 'idade'   (gravou 3: prefixo numérico)",
    replace: "-- 1265 Data truncated for column 'idade' at row 1       (gravou 3: prefixo numérico)",
  },
  {
    find: "não acha a linha que guardou <code>'42 '</code> como texto",
    replace: "não acha a linha que guardou <code>'42a'</code> como texto",
  },
  {
    find: "Em todos, <code>-&gt;</code> devolve JSON e <code>-&gt;&gt;</code> devolve texto, mas o lado direito muda:",
    replace: "Em todos, <code>-&gt;</code> devolve JSON e <code>-&gt;&gt;</code> devolve o valor solto (texto no PostgreSQL e no MySQL; no SQLite, texto, inteiro ou real, conforme o valor), mas o lado direito muda:",
  },
  {
    find: "algo que nenhum dos outros três tem. Mover linhas entre tabelas vira um comando atômico:",
    replace: "algo que MySQL e SQLite não têm (no SQL Server, o caminho é <code>DELETE … OUTPUT deleted.* INTO</code>). Mover linhas entre tabelas vira um comando atômico:",
  },
  // ---- c32: tsm_system_rows existe no servidor do app; uniq do ClickHouse não é HLL; índices do DuckDB ----
  {
    find: "acrescenta o método <code>SYSTEM_ROWS</code>; ela não está disponível neste ambiente:</p>",
    replace: "acrescenta o método <code>SYSTEM_ROWS</code>; ela vem com o servidor, mas não está instalada no banco da loja:</p>",
  },
  {
    find: "PostgreSQL (servidor com contrib)</figcaption><pre><code data-lang=\"postgresql (servidor com contrib)\">",
    replace: "PostgreSQL (extensões do contrib)</figcaption><pre><code data-lang=\"postgresql (extensões do contrib)\">",
  },
  {
    find: "<code>uniq</code> (ClickHouse) e da extensão",
    replace: "<code>uniqCombined</code> e <code>uniqHLL12</code> (ClickHouse) e da extensão",
  },
  {
    find: "<code>uniq</code> é um HLL;",
    replace: "<code>uniq</code> é uma contagem aproximada de distintos (por amostragem de hashes; os HLL do ClickHouse são <code>uniqHLL12</code> e <code>uniqCombined</code>);",
  },
  {
    find: "-- aproximado (HLL-like)",
    replace: "-- aproximado               ",
  },
  {
    find: "ClickHouse e DuckDB têm índices esparsos (min/max por bloco), não B-trees por linha.",
    replace: "O índice principal do ClickHouse e os zonemaps do DuckDB são esparsos (uma entrada ou um min/max por bloco), feitos para pular blocos, não para achar uma linha.",
  },
  // ---- c01: FKs da cliente 1, índice GIN que a loja não tem, DISTINCT e o que muda a ordem física ----
  {
    find: "<div class=\"x-hint\">Ela tem pedidos e indicou outros clientes.</div>",
    replace: "<div class=\"x-hint\">Ela tem pedidos, avaliações e indicou outros clientes.</div>",
  },
  {
    find: "Duas FKs protegem a cliente 1: <code>pedidos.cliente_id</code> e a autorreferência <code>clientes.indicado_por</code>.",
    replace: "Três FKs protegem a cliente 1: <code>pedidos.cliente_id</code>, <code>avaliacoes.cliente_id</code> e a autorreferência <code>clientes.indicado_por</code>.",
  },
  {
    find: "um array funciona bem (e tem índice GIN).",
    replace: "um array funciona bem (e aceita índice GIN).",
  },
  {
    find: "então <code>DISTINCT</code> sempre custa uma ordenação ou um hash:",
    replace: "então <code>DISTINCT</code> quase sempre custa uma ordenação ou um hash (a exceção é a entrada já chegar ordenada de um índice):",
  },
  {
    find: "com <code>VACUUM</code>, com reaproveitamento de espaço livre e com",
    replace: "com <code>VACUUM FULL</code>, com o reaproveitamento do espaço que o <code>VACUUM</code> libera e com",
  },
  // ---- c03: o VACUUM comum não move linhas ----
  {
    find: "a ordem física muda com <code>VACUUM</code>, com <code>UPDATE</code>s na tabela de origem,",
    replace: "a ordem física muda com <code>UPDATE</code>s na tabela de origem (e com o espaço que o <code>VACUUM</code> libera para as próximas escritas),",
  },
  // ---- c07: hashed SubPlan, CTE materializada, Eletrônicos, cidades, termo recursivo e memória da recursão ----
  {
    find: "Funciona bem enquanto a hash cabe em <code>work_mem</code>. Se o planner estimar que não cabe",
    replace: "Funciona bem enquanto a hash cabe em <code>work_mem</code> × <code>hash_mem_multiplier</code>. Se o planner estimar que não cabe",
  },
  {
    find: "O resultado materializado não tem índices nem estatísticas de coluna, então joins sobre um <code>CTE Scan</code> são planejados com estimativas genéricas.",
    replace: "O resultado materializado não tem índices, e filtros de fora não entram nele. Até o PostgreSQL 16 também não havia estatísticas de coluna, e joins sobre um <code>CTE Scan</code> eram planejados com estimativas genéricas; desde o 17, o planner aproveita as estatísticas da coluna de origem quando a coluna da CTE é uma referência simples a ela.",
  },
  {
    find: "Categorias sem produto direto (Eletrônicos tem só o Kindle; Casa, Livros e Computadores não têm nenhum) somem por causa do <code>CROSS JOIN</code>, que é o pedido.",
    replace: "Categorias sem produto direto (Casa, Livros e Computadores) somem por causa do <code>CROSS JOIN</code>, que é o pedido; Eletrônicos aparece com uma linha só, porque tem só o Kindle.",
  },
  {
    find: "Com 12 cidades é instantâneo.",
    replace: "Com 11 cidades é instantâneo.",
  },
  {
    find: "<li>Agregados e <code>GROUP BY</code> sobre a autorreferência (<code>42P19</code>): o agregado veria só uma iteração, não o conjunto.</li>",
    replace: "<li>Funções de agregação sobre a autorreferência (<code>42P19</code>): o agregado veria só uma iteração, não o conjunto. <code>GROUP BY</code> sem agregado, <code>DISTINCT</code> e window functions são aceitos, e também só enxergam as linhas da iteração.</li>",
  },
  {
    find: "<li><code>ORDER BY</code>, <code>LIMIT</code> e <code>OFFSET</code> no termo recursivo (<code>0A000</code>, não implementado).</li>",
    replace: "<li><code>ORDER BY</code>, <code>LIMIT</code> e <code>OFFSET</code> escritos depois do termo recursivo sem parênteses (<code>0A000</code>, não implementado): ali eles pertencem à união inteira. Com o termo recursivo entre parênteses são aceitos, e valem para as linhas de cada iteração.</li>",
  },
  {
    find: "O termo recursivo não pode agregar, ordenar, limitar nem referenciar a CTE em subconsulta ou outer join.",
    replace: "O termo recursivo não pode usar funções de agregação nem referenciar a CTE em subconsulta ou outer join; <code>ORDER BY</code> e <code>LIMIT</code> só entre parênteses.",
  },
  {
    find: "Com <code>UNION ALL</code>, o PostgreSQL só precisa guardar a working table atual e a intermediária; o resultado acumulado vai sendo entregue para cima. Com <code>UNION</code>, ele também mantém uma tabela hash com <strong>todas</strong> as linhas já produzidas, para descartar duplicatas: a memória cresce com o resultado inteiro, e se passar de <code>work_mem</code> a recursão fica mais lenta.",
    replace: "Com <code>UNION ALL</code>, o nó <code>Recursive Union</code> só precisa guardar a working table atual e a intermediária; o resultado vai sendo entregue para cima, onde o <code>CTE Scan</code> o acumula inteiro (em memória até <code>work_mem</code>, depois em disco). Com <code>UNION</code>, o <code>Recursive Union</code> também mantém uma tabela hash com <strong>todas</strong> as linhas já produzidas, para descartar duplicatas: ela fica em memória e cresce com o resultado inteiro, sem respeitar <code>work_mem</code>.",
  },
  // ---- c08: ilhas do exemplo, dense_rank e a versão da Run Condition ----
  {
    find: "Os primeiros dias de janeiro têm buracos entre si, e cada um ganha uma chave <code>ilha</code> diferente.",
    replace: "Nos primeiros dias de janeiro as ilhas são curtas (4 e 5, 7, 10, 12 e 13, 17 a 19): a chave <code>ilha</code> muda a cada buraco.",
  },
  {
    find: "Outra opção é trocar <code>row_number</code> por <code>dense_rank</code> sobre os pedidos brutos.",
    replace: "Outra opção é trocar <code>row_number</code> por <code>dense_rank</code> sobre os pedidos brutos e contar <code>count(DISTINCT mes)</code> por ilha, em vez de <code>count(*)</code>.",
  },
  {
    find: "<code>count(…)</code> (e também <code>ntile</code>, <code>percent_rank</code> e <code>cume_dist</code>), funções monotônicas,",
    replace: "<code>count(…)</code> (e, desde o 16, também <code>ntile</code>, <code>percent_rank</code> e <code>cume_dist</code>), funções monotônicas,",
  },
  // ---- c09: o plano com pouca memória, SetOp, as cinco formas e a resolução de tipos do VALUES ----
  {
    find: "<pre class=\"x-src\">SET LOCAL work_mem = '256kB';\nEXPLAIN (ANALYZE, COSTS OFF, TIMING OFF, SUMMARY OFF)\nSELECT usuario_id FROM acessos_app\nUNION\nSELECT usuario_id FROM acessos_web;</pre></div>\n\n<p>Agora o nó mostra mais de um <code>Batch</code> e uma linha de <code>Disk Usage</code>: parte da tabela hash foi para arquivos temporários e voltou.",
    replace: "<pre class=\"x-src\">SET LOCAL work_mem = '256kB';\nSET LOCAL enable_sort = off;   -- sem isto o planner troca o hash por ordenação em disco\nEXPLAIN (ANALYZE, COSTS OFF, TIMING OFF, SUMMARY OFF)\nSELECT usuario_id FROM acessos_app\nUNION\nSELECT usuario_id FROM acessos_web;</pre></div>\n\n<p>Agora o nó mostra mais de um <code>Batch</code> e uma linha de <code>Disk Usage</code>: parte da tabela hash foi para arquivos temporários e voltou. (Com tão pouca memória, o planner preferiria ordenar cada ramo em disco e deduplicar com <code>Unique</code>; o <code>enable_sort = off</code> está ali para manter o hash à vista.)",
  },
  {
    find: "Os dois ramos são sempre lidos por inteiro e depois combinados.",
    replace: "Os dois ramos são lidos por inteiro e depois combinados (o PostgreSQL 18 só deixa de ler o lado direito quando o esquerdo não devolve nenhuma linha).",
  },
  {
    find: "Há quatro jeitos comuns de escrever isso",
    replace: "Há cinco jeitos comuns de escrever isso",
  },
  {
    find: "<div class=\"x-title\">As quatro formas lado a lado</div>",
    replace: "<div class=\"x-title\">As cinco formas lado a lado</div>",
  },
  {
    find: "A resolução de tipos de cada coluna é exatamente a do <code>UNION</code>: um <code>VALUES</code> com várias linhas é, semanticamente, um <code>UNION ALL</code> de <code>SELECT</code>s de uma linha.",
    replace: "A resolução de tipos de cada coluna segue as regras do <code>UNION</code>, com uma diferença: o <code>VALUES</code> olha todas as linhas da coluna de uma vez, e o <code>UNION</code> resolve par a par. <code>VALUES (NULL), (NULL), (1)</code> funciona; a cadeia de <code>UNION ALL</code> equivalente cai na armadilha dos três ramos.",
  },
  // ---- c10: entregamos contém entrega; o PG 18 tem WITHOUT OVERLAPS ----
  {
    find: "não acha “entregamos”, acha “reentrega”",
    replace: "não acha “entregue”, acha “reentrega”",
  },
  {
    find: "Isso não dá para garantir com <code>CHECK</code> nem com trigger sem condição de corrida:",
    replace: "Isso não dá para garantir com <code>CHECK</code>, nem com um trigger que só consulta a tabela, sem condição de corrida:",
  },
  {
    find: "(com <code>btree_gist</code>) é a única forma sem corrida de impedir sobreposição; violação é <code>23P01</code>.",
    replace: "(com <code>btree_gist</code>) é a forma declarativa de impedir sobreposição sem corrida; violação é <code>23P01</code>. O PG 18 trouxe o atalho do padrão: <code>UNIQUE (sala_id, periodo WITHOUT OVERLAPS)</code>.",
  },
  // ---- c11: o CASCADE do DROP não é exigido pelas FKs entre as tabelas listadas ----
  {
    find: "(necessário porque há FKs entre as tabelas)",
    replace: "(aqui é só precaução: com as quatro tabelas no mesmo <code>DROP</code>, as FKs entre elas não impedem nada; ele seria necessário para derrubar uma delas sozinha)",
  },
  // ---- c13: unicidade na tabela particionada, float para numeric, MySQL 5.7 e o alcance da injeção ----
  {
    find: "e os ids passam a ser únicos na tabela inteira. Repare que a PK precisa incluir",
    replace: "e os ids deixam de colidir entre anos, porque vêm de uma única identity (a PK só garante o par <code>(id, vendido_em)</code>). Repare que a PK precisa incluir",
  },
  {
    find: "o PostgreSQL converte cada <code>float8</code> para o decimal mais curto que o representa (0.1 vira 0.1)",
    replace: "o cast de <code>float8</code> para <code>numeric</code> arredonda para 15 dígitos significativos (0.1 vira 0.1), o que descarta o resíduo binário",
  },
  {
    find: "um valor como <code>19.995</code> gravado em float pode virar 19.99 ou 20.00 dependendo da representação binária (19.995 é, em binário, um pouco menos que 19.995), e é melhor saber disso antes.",
    replace: "um valor como <code>19.995</code> gravado em float vira 20.00 por este caminho (o cast para <code>numeric</code> descarta o resíduo binário e o <code>round</code> de <code>numeric</code> leva o meio para cima), mas pode virar 19.99 em quem arredonda o próprio float, e é melhor saber disso antes.",
  },
  {
    find: "desligado (o padrão até a versão 5.7)",
    replace: "desligado (o padrão até a versão 5.6; a 5.7 passou a ligá-lo)",
  },
  {
    find: "Com um termo como <code>x'; DROP TABLE clientes; --</code>, o estrago depende dos privilégios do usuário que executa.",
    replace: "Nesta função o estrago fica no alcance de um <code>SELECT</code> (ler o que não devia, inclusive de outras tabelas com <code>UNION</code>), porque <code>RETURN QUERY EXECUTE</code> recusa mais de um comando. Numa aplicação que concatena e manda o texto direto, um termo como <code>x'; DROP TABLE clientes; --</code> executa, e o estrago depende dos privilégios do usuário.",
  },
  // ---- c12: quais comentários órfãos a FK impediria; jsonpath de faixa não usa GIN ----
  {
    find: "Com FK, os dois primeiros casos teriam sido impedidos (ou tratados com <code>ON DELETE</code>), e o terceiro não teria como ser digitado.",
    replace: "Com FK, o primeiro e o terceiro casos teriam sido impedidos (ou tratados com <code>ON DELETE</code>), e o segundo não teria como ser digitado.",
  },
  {
    find: "ou, tipada e indexável, <code>WHERE atributos @? '$.ram_gb ? (@ &gt;= 16)'</code>.",
    replace: "ou, tipada, <code>WHERE atributos @? '$.ram_gb ? (@ &gt;= 16)'</code> (o índice GIN só aproveita JSON path de igualdade; para faixa, o índice certo é um B-tree em <code>((atributos-&gt;&gt;'ram_gb')::int)</code>).",
  },
  // ---- c14: índice COLLATE "C" atende o LIKE sem mudar a consulta; chaves WITHOUT OVERLAPS usam GiST ----
  {
    find: "Mas aí a consulta também precisa dizer <code>email COLLATE \"C\" LIKE …</code> para casar com o índice, porque a expressão indexada é <code>email COLLATE \"C\"</code>, não <code>email</code>. Com <code>text_pattern_ops</code> a consulta não muda, e é por isso que ela é a resposta usual.",
    replace: "Para o <code>LIKE</code> com prefixo a consulta também não muda: o planner olha a collation do índice, não a da expressão. A diferença aparece nas outras comparações: esse índice só atende <code>=</code>, <code>&lt;</code>, <code>&gt;</code> e <code>ORDER BY</code> se a consulta disser <code>email COLLATE \"C\"</code>, e o de <code>text_pattern_ops</code> atende a igualdade, mas nunca faixa nem ordenação.",
  },
  {
    find: "toda <code>PRIMARY KEY</code> e toda constraint <code>UNIQUE</code> é implementada por um índice B-tree único, criado automaticamente com o nome da constraint.",
    replace: "toda <code>PRIMARY KEY</code> e toda constraint <code>UNIQUE</code> é implementada por um índice B-tree único, criado automaticamente com o nome da constraint (a exceção são as chaves temporais <code>WITHOUT OVERLAPS</code> do PostgreSQL 18, que usam GiST).",
  },
  // ---- c15: letras de stxkind, Incremental Sort é um nó, auto_explain.log_format ----
  {
    find: "(d = dependencies, f = ndistinct, m = mcv)",
    replace: "(d = ndistinct, f = dependencies, m = mcv)",
  },
  {
    find: "guarda os tipos como letras (<code>d</code>, <code>m</code>)",
    replace: "guarda os tipos como letras (<code>f</code> de dependências funcionais, <code>m</code> de MCV; <code>d</code> é ndistinct)",
  },
  {
    find: "<li><code>Incremental Sort</code>: a entrada já está ordenada por um prefixo da chave (<code>Presorted Key</code>); ordena só grupos com prefixo igual.</li>",
    replace: "<li><code>Incremental Sort</code> não é um método do <code>Sort</code>, é outro nó: a entrada já está ordenada por um prefixo da chave (<code>Presorted Key</code>), e ele ordena só grupos com prefixo igual, mostrando o método usado em cada grupo.</li>",
  },
  {
    find: "faz com <code>log_format = json</code>)",
    replace: "faz com <code>auto_explain.log_format = json</code>)",
  },
  // ---- c16: contraexemplo da divisão inteira, vendas do usuário 42, ILIKE, página do OFFSET, coluna renomeada, o que muda reltuples ----
  {
    find: "<code>x * 2 &gt; 7</code> com <code>x int</code> não é o mesmo que <code>x &gt; 7 / 2</code> (que é <code>x &gt; 3</code>).",
    replace: "<code>x * 2 &gt;= 7</code> com <code>x int</code> não é o mesmo que <code>x &gt;= 7 / 2</code> (que é <code>x &gt;= 3</code>, e deixa passar o 3).",
  },
  {
    find: "O resultado começa com as três vendas mais antigas do usuário 42",
    replace: "O resultado começa com as duas vendas mais antigas do usuário 42",
  },
  {
    find: "tempo de leitura/escrita em blk_read_time etc.",
    replace: "tempo de leitura/escrita em shared_blk_read_time etc.",
  },
  {
    find: "<code>ILIKE</code> com B-tree nunca funciona (repare que o planner não tenta).",
    replace: "<code>ILIKE</code> com B-tree não funciona quando o prefixo tem letras, que é o caso comum (repare que o planner não tenta); só um prefixo sem letras, como <code>'123%'</code>, é aproveitado.",
  },
  {
    find: "Para a página 5.000 de 20 itens, o banco gera 100.020 linhas",
    replace: "Para a página 5.001 de 20 itens, o banco gera 100.020 linhas",
  },
  {
    find: "Esses números só mudam com <code>ANALYZE</code> (manual ou do autovacuum).",
    replace: "As estatísticas de coluna só mudam com <code>ANALYZE</code> (manual ou do autovacuum); <code>reltuples</code> e <code>relpages</code> também são atualizados por <code>VACUUM</code> e <code>CREATE INDEX</code>.",
  },
  // ---- c17: o Vitess divide faixas, não move shards lógicos fixos ----
  {
    find: "sistemas como Citus e Vitess usam uma variação mais simples e igualmente eficaz:",
    replace: "sistemas como o Citus (e o Redis Cluster, com seus 16.384 slots) usam uma variação mais simples e igualmente eficaz:",
  },
  {
    find: "sem recalcular o hash de nenhuma chave.</p>\n\n<h3>Citus: sharding dentro do PostgreSQL",
    replace: "sem recalcular o hash de nenhuma chave. O Vitess segue outro caminho: os shards são faixas do espaço de chaves, e crescer é dividir uma faixa em duas, copiando os dados com o sistema no ar.</p>\n\n<h3>Citus: sharding dentro do PostgreSQL",
  },
  // ---- c18: fsync religado não sincroniza o que passou, sobras de conexão única, READ ONLY no meio da transação ----
  {
    find: "volte para <code>on</code> e rode <code>CHECKPOINT</code> (ou reinicie) para garantir que tudo foi para o disco.",
    replace: "volte para <code>on</code> e force o sistema a gravar tudo (<code>initdb --sync-only</code> no diretório de dados, <code>sync</code> ou reiniciar a máquina): um <code>CHECKPOINT</code> depois só sincroniza o que for alterado dali em diante.",
  },
  {
    find: "fsync = off durante a carga, depois on + checkpoint",
    replace: "fsync = off durante a carga, depois on + initdb --sync-only",
  },
  {
    find: "Perder os últimos centésimos de segundo de cliques",
    replace: "Perder os últimos décimos de segundo de cliques",
  },
  {
    find: "Aqui só existe uma conexão, então <code>xmin</code> e <code>xmax</code> coincidem e a lista está vazia.",
    replace: "Se nenhuma outra transação estiver escrevendo neste momento, <code>xmin</code> e <code>xmax</code> coincidem e a lista está vazia.",
  },
  {
    find: "Aqui não há outras transações, então o snapshot seguro é imediato;",
    replace: "Sem outra transação serializável de escrita em andamento, o snapshot seguro é imediato;",
  },
  {
    find: "o mesmo vale para <code>READ ONLY</code> e <code>DEFERRABLE</code>.",
    replace: "o mesmo vale para <code>DEFERRABLE</code> e para voltar a <code>READ WRITE</code> (ligar <code>READ ONLY</code> pode ser feito a qualquer momento).",
  },
  // ---- c19: catalog_xmin só segura os catálogos; o HOT é decidido por UPDATE; sobra de sessão única ----
  {
    find: "Um replication slot lógico cujo consumidor está desligado.",
    replace: "Um replication slot físico cujo <code>xmin</code> ficou parado porque a réplica saiu do ar.",
  },
  {
    find: "o slot mantém <code>catalog_xmin</code> (e, se for físico com feedback, <code>xmin</code>).",
    replace: "o slot físico mantém o <code>xmin</code> que a réplica informou por último (um slot lógico parado só tem <code>catalog_xmin</code>, que segura os catálogos e o WAL, não as tabelas comuns).",
  },
  {
    find: "<li>o <code>xmin</code> e o <code>catalog_xmin</code> de cada replication slot;</li>",
    replace: "<li>o <code>xmin</code> de cada replication slot (o <code>catalog_xmin</code> dos slots lógicos segura só as tabelas de catálogo);</li>",
  },
  {
    find: "-- 3. pg_replication_slots: slot inativo com xmin/catalog_xmin antigo.",
    replace: "-- 3. pg_replication_slots: slot inativo com xmin antigo (catalog_xmin antigo prende só os catálogos e o WAL).",
  },
  {
    find: "desliga o HOT para a tabela toda.",
    replace: "tira o HOT de todo <code>UPDATE</code> que mexe nela; se quase todo <code>UPDATE</code> mexe, como em <code>updated_at</code>, a tabela fica sem HOT.",
  },
  {
    find: "Um índice numa coluna “quente” desliga o HOT da tabela.",
    replace: "Um índice numa coluna “quente” tira o HOT de todo <code>UPDATE</code> que a altera.",
  },
  {
    find: "aqui ele é praticamente o próximo xid, porque não existe outra sessão.",
    replace: "aqui ele é praticamente o próximo xid, porque nenhuma outra sessão segura um snapshot ou um xid antigo.",
  },
  // ---- c20: a validação da FK não trava linhas do pai; tabelas sem ANALYZE não caem em Seq Scan ----
  {
    find: "o <code>RowShareLock</code> em <code>pais</code> vem da consulta de validação, que trava os pais com <code>FOR KEY SHARE</code>.)",
    replace: "o <code>RowShareLock</code> em <code>pais</code> é pego pelo próprio <code>ALTER TABLE</code> para a consulta de validação, um anti-join que não trava linha nenhuma.)",
  },
  {
    find: "Faça a mesma leitura em <code>jobs</code>, com 10 linhas: o planner prefere Seq Scan e você recebe um único lock de <code>relation</code>, ou seja, para o SSI a busca “por intervalo” virou uma leitura da tabela inteira.",
    replace: "Leia agora <code>jobs</code> por uma coluna sem índice (<code>WHERE worker IS NULL</code>): o plano é Seq Scan e você recebe um único lock de <code>relation</code>, ou seja, para o SSI o filtro virou uma leitura da tabela inteira.",
  },
  {
    find: "garante que a busca pela PK use o índice.",
    replace: "tem linhas suficientes para que três ids vizinhos caiam na mesma página do heap.",
  },
  {
    find: "Numa tabela minúscula, como <code>contas</code>, o planner faria Seq Scan e o lock já nasceria na relação inteira.",
    replace: "Quando o plano é Seq Scan (um filtro sem índice, como <code>SELECT * FROM contas WHERE saldo &gt; 0</code>), o lock já nasce na relação inteira.",
  },
  // ---- c21: o app é um servidor com vários processos; tipos preferidos; tamanho da gramática ----
  {
    find: "Aqui aparece uma linha só. O <code>max_connections</code> existe, mas é a configuração de um servidor que este processo nunca vai ser.",
    replace: "O servidor do app mostra quase todos; falta o <code>autovacuum launcher</code>, porque o autovacuum está desligado de propósito, e aparecem os <code>io worker</code> do PostgreSQL 18. O <code>max_connections</code> é o teto de conexões desse servidor.",
  },
  {
    find: "na categoria <code>N</code> (numérica) o preferido é <code>float8</code>; na <code>S</code> (string), <code>text</code>.",
    replace: "na categoria <code>N</code> (numérica) os preferidos são <code>float8</code> e <code>oid</code>, e só o primeiro tem <code>round</code>; na <code>S</code> (string), <code>text</code>.",
  },
  {
    find: "um parser LALR(1) com algumas centenas de regras)",
    replace: "um parser LALR(1) com centenas de não-terminais e milhares de regras)",
  },
  // ---- c22: limites que eram do ambiente de origem, t_hoff com nulos, tamanho do anel de leitura ----
  {
    find: "Este ambiente tem limites: um único backend sem checkpointer, bgwriter, walwriter nem autovacuum; <code>fsync</code> desligado; sem <code>lz4</code> e sem <code>pg_freespacemap</code>. As estruturas em disco e na memória são as mesmas de um servidor.",
    replace: "O servidor do app tem duas diferenças para um de produção: o autovacuum fica desligado de propósito, para os exemplos darem sempre o mesmo resultado, e a extensão <code>pg_freespacemap</code> não está instalada. O resto (checkpointer, background writer, walwriter, <code>fsync</code> ligado, <code>lz4</code>) é o de qualquer servidor.",
  },
  {
    find: "(24 sem nulos, 32 com até 72 colunas…)",
    replace: "(24 sem nulos ou até 8 colunas, 32 com nulos até 72 colunas…)",
  },
  {
    find: "5.200 páginas lidas, algumas dezenas no cache",
    replace: "5.200 páginas lidas, pouco mais de cem no cache",
  },
  {
    find: "(<code>BAS_BULKREAD</code>, 256 KB, um pouco mais quando a leitura é combinada)",
    replace: "(<code>BAS_BULKREAD</code>, 256 KB mais uma folga para as leituras combinadas; neste servidor, pouco mais de 1 MB)",
  },
  // ---- c24: Materialize não é bloqueante; números de memória medidos no app ----
  {
    find: "  <li><code>Materialize</code>: guarda a saída do filho para reler várias vezes.</li>\n",
    replace: "",
  },
  {
    find: "<p>Esses nós <strong>materializam</strong> e quebram o pipeline.",
    replace: "<p>Esses nós <strong>materializam</strong> e quebram o pipeline. (O nó <code>Materialize</code>, apesar do nome, não entra na lista: ele repassa cada linha assim que a lê e guarda uma cópia para as releituras.)",
  },
  {
    find: "Sort, Hash, HashAggregate, Materialize e bitmaps têm startup alto",
    replace: "Sort, Hash, HashAggregate e bitmaps têm startup alto",
  },
  {
    find: "ficou por volta de 94 kB: dentro dos 128 kB de <code>hash_mem</code>.",
    replace: "ficou por volta de 164 kB, um pouco acima dos 128 kB de <code>hash_mem</code>: o limite não é rígido, e o número inclui o array de buckets.",
  },
  {
    find: "(cerca de 12 MB), quase o dobro dos 6,6 MB",
    replace: "(cerca de 14 MB), pouco mais que o dobro dos 6,6 MB",
  },
  // ---- c23: metapage lida no planejamento, sexta folha pela metade, L1 da LSM ----
  {
    find: "Se for o primeiro acesso ao índice na sessão, aparece mais uma: a metapage, antes de ir para o cache.",
    replace: "No primeiro acesso ao índice na sessão há mais uma leitura, a da metapage, mas ela acontece no planejamento (aparece em <code>Planning: Buffers</code>) e fica no cache; o nó mostra as mesmas 4 páginas.",
  },
  {
    find: "-- 6 folhas, todas cheias",
    replace: "-- 6 folhas: cinco cheias e a última pela metade",
  },
  {
    find: "L1 (faixas disjuntas, 10× L0)",
    replace: "L1 (faixas disjuntas, ~ L0)",
  },
  // ---- c26: o DETAIL do WITH CHECK OPTION não vaza colunas para quem só tem a view ----
  {
    find: "O <code>DETAIL</code> mostra a linha que falhou, com todas as colunas da tabela base (inclusive as que a view esconde). Isso é um vazamento menor a considerar quando a view é usada como fronteira de segurança.",
    replace: "O <code>DETAIL</code> mostra a linha que falhou, com todas as colunas da tabela base (inclusive as que a view esconde), porque quem está rodando tem <code>SELECT</code> na tabela. Para um usuário que só tem privilégio na view, o PostgreSQL mostra apenas as colunas que ele mesmo forneceu, então a mensagem não é um canal de vazamento.",
  },
  // ---- c27: pg_has_role com SET, RETURN QUERY EXECUTE recusa o DELETE, formato do pgaudit, escapeIdentifier do pg ----
  {
    find: "As funções <code>pg_has_role(role, grupo, 'USAGE')</code> e <code>pg_has_role(role, grupo, 'MEMBER')</code> respondem às duas perguntas: “tem os privilégios agora?” e “pode assumir?”.",
    replace: "A função <code>pg_has_role(role, grupo, modo)</code> responde a três perguntas: <code>'USAGE'</code>, “tem os privilégios agora?”; <code>'SET'</code>, “pode assumir com <code>SET ROLE</code>?”; <code>'MEMBER'</code>, “é membro, direto ou indireto?”, qualquer que seja a opção.",
  },
  {
    find: "a pergunta certa quase sempre é <code>MEMBER</code>: quem <em>pode</em> agir como a role, não só quem age automaticamente.",
    replace: "a pergunta certa quase sempre é <code>MEMBER</code>: quem <em>pode</em> agir como a role, não só quem age automaticamente. (Desde o 16, quando uma concessão pode ter <code>SET FALSE</code>, o modo exato para “pode fazer <code>SET ROLE</code>” é <code>'SET'</code>; aqui os dois coincidem.)",
  },
  {
    find: "E como <code>EXECUTE</code> aceita várias instruções num texto só quando não há parâmetros, a mesma função aceitaria <code>'; DELETE FROM c27.documentos; --</code>.",
    replace: "Apagar por aqui não dá, porque <code>RETURN QUERY EXECUTE</code> exige que toda instrução do texto devolva linhas e recusa um <code>; DELETE FROM c27.documentos; --</code>. Num <code>EXECUTE</code> simples, sem <code>RETURN QUERY</code> e sem parâmetros, o mesmo texto rodaria as duas instruções.",
  },
  {
    find: "# AUDIT: SESSION,1,1,WRITE,UPDATE,TABLE,public.contas,UPDATE contas SET saldo = $1 WHERE id = $2,&lt;none&gt;",
    replace: "# AUDIT: SESSION,1,1,WRITE,UPDATE,,,UPDATE contas SET saldo = $1 WHERE id = $2,\"150.00,42\"",
  },
  {
    find: "const col = pool.escapeIdentifier?.(ordenarPor) ?? `\"${ordenarPor.replace(/\"/g, '\"\"')}\"`;",
    replace: "const col = escapeIdentifier(ordenarPor);   // exportada pelo pacote pg (8.11+); também existe em client",
  },
  // ---- c33: ORDER BY 1::text é uma constante e não ordena; função SQL em texto é conferida na criação; padding; exceção dos pinned ----
  {
    find: "WHERE c.oid = 'c33.v_pedido_cliente'::regclass\nORDER BY 1::text, 2;",
    replace: "WHERE c.oid = 'c33.v_pedido_cliente'::regclass\nORDER BY a.grantee::regrole::text, 2;",
  },
  {
    find: "&lt;@ c.conkey)\nORDER BY 1::text, 2;",
    replace: "&lt;@ c.conkey)\nORDER BY c.conrelid::regclass::text, 2;",
  },
  {
    find: "ORDER BY 2::text;",
    replace: "ORDER BY relation::regclass::text;",
  },
  {
    find: "ORDER BY 1::text;",
    replace: "ORDER BY c.oid::regclass::text;",
  },
  {
    find: "ORDER BY 1::text, 2::text;",
    replace: "ORDER BY r.indexrelid::regclass::text, c.indexrelid::regclass::text;",
  },
  {
    find: "GROUP BY 1 ORDER BY 2, 1::text;",
    replace: "GROUP BY 1 ORDER BY 2, view_oid::regclass::text;",
  },
  {
    find: "ORDER BY 1, 2::text;",
    replace: "ORDER BY 1, c.oid::regclass::text;",
  },
  {
    find: "<li><strong>PL/pgSQL</strong> (e funções SQL escritas com <code>AS '…'</code>): o corpo é texto em <code>prosrc</code>. Na criação, o validador da linguagem confere a sintaxe; os nomes de tabela só são resolvidos quando a função executa.",
    replace: "<li><strong>PL/pgSQL</strong> (e funções SQL escritas com <code>AS '…'</code>): o corpo é texto em <code>prosrc</code>. Na criação, o validador do PL/pgSQL confere só a sintaxe, e os nomes de tabela são resolvidos quando a função executa; o da linguagem SQL confere também os nomes, mas descarta a análise e guarda só o texto.",
  },
  {
    find: "Com <code>total</code> declarado antes de <code>nome</code>, o padding sumiria:",
    replace: "Com <code>total</code> como primeira coluna, o padding sumiria:",
  },
  {
    find: "se recusa a removê-los, mesmo com <code>CASCADE</code>, mesmo para superusuário.",
    replace: "se recusa a removê-los, mesmo com <code>CASCADE</code>, mesmo para superusuário (há poucas exceções, como o schema <code>public</code>, de OID 2200, que pode ser removido).",
  },
];

export function adapt(html) {
  for (const { find, replace, times = 1 } of [...adaptations, ...corrections]) {
    const found = html.split(find).length - 1;
    if (found !== times) throw new Error(`adaptação: esperava ${times} ocorrência(s), achei ${found}: ${find.slice(0, 90)}`);
    html = html.replaceAll(find, () => replace);
  }
  return html;
}
