# Gotchas

Coisas que custaram tempo neste projeto e a regra que evita repetir.

## Visual

- **O app segue o Liquid Glass do macOS 26, não o visual antigo.** A primeira versão desenhava
  botões e cartões à mão, com cores fixas, e parecia um app legado ao lado do Language Model
  Builder. Regra: botões com `.glass`/`.glassProminent`, grupos de botões em `ActionBar`
  (`GlassEffectContainer`), vidro só na camada de controles e conteúdo em superfícies discretas
  com cantos concêntricos (`Theme.cardRadius`/`innerRadius`). Nada de `ButtonStyle` próprio.
- **Itens `.primaryAction` da barra não vão para a direita quando há inspector.** Ficam colados no
  título. Regra: o botão do painel mora na `.toolbar` do conteúdo do inspector (com
  `ToolbarSpacer(.flexible)`); com o painel fechado, volta para a barra principal.
- **`safeAreaInset` no `List` da barra lateral deixa o texto da lista por baixo do rodapé.** O
  efeito de borda de rolagem não vale para o `List`. Regra: rodapé num `VStack` abaixo da lista.

- **O painel da direita precisa ser preso ao `NavigationSplitView`, não ao detalhe.** Preso ao
  detalhe, ele fica embaixo da barra e com o fundo escuro do conteúdo, diferente do app de
  referência. Regra: `.inspector` no split view, com fundo `BehindWindowMaterial()`. Só isso já
  dá a coluna de altura total.
- **`.toolbarBackgroundVisibility(.hidden, for: .windowToolbar)` desliga o efeito de borda da
  rolagem.** Uma versão deste arquivo o recomendava para o painel; com ele, o texto de qualquer
  tela que rola passava nítido por baixo do caminho na barra. Regra: não usar. A barra fica com o
  fundo que o sistema desenha, e cada tela escolhe só o estilo do efeito
  (`.scrollEdgeEffectStyle(.hard, for: .top)` na leitura, `.soft` nas telas de trabalho).
- **Cor fixa de fundo some mal no painel translúcido.** Regra: dentro do painel e no código no
  meio do texto, `Theme.fill`, `Theme.inlineCode` e `Theme.selection` (branco com opacidade).
- **Títulos na fonte do sistema, serifa só no texto corrido.** `Theme.pageTitle`,
  `sectionTitle`, `screenTitle`; coluna de leitura `Theme.measure` centrada, e cartões, figuras,
  tabelas e código saem dela até `Theme.pageWidth` (`GuideBlock.isWide`).
- **`.clipped()` no `ScrollView` não é remédio para vidro aparecendo atrás da barra.** O sintoma
  (botões em vidro de um cartão nítidos atrás dos controles da barra) vinha da barra com o fundo
  escondido, e o recorte só o disfarçava, cortando também o conteúdo que deveria rolar por baixo
  da barra, desfocado. Regra: nenhum `.clipped()` em `ScrollView` de página. O único que sobrou
  está no cabeçalho das Boas-vindas, onde recorta o brilho desfocado que passa da própria faixa.
- **Desde o macOS 14, `NSView` não recorta o próprio desenho (`clipsToBounds = false`).** A
  margem de números do editor desenhava uma linha até o topo da janela. Regra: o editor liga
  `clipsToBounds` no scroll view e na régua.
- **`ScrollView([.horizontal, .vertical])` centraliza conteúdo menor que ele.** A grade de
  resultado ficava no meio do painel. Regra: `.defaultScrollAnchor(.topLeading)`.
- **Botão só com `Image(systemName:)` recebe do VoiceOver o nome do símbolo, às vezes errado**
  ("Ir ao final" no botão de voltar ao início). Regra: `Label("…", systemImage:)` com
  `.labelStyle(.iconOnly)`.
- **Um `NSScrollView` dentro da página prende a roda do mouse.** Regra: os editores usam
  `PassthroughScrollView`, que repassa a rolagem vertical quando não tem o que rolar.
- **Controle repetido no inspector e na tela é ruído.** O inspector explica; os controles ficam
  num lugar só.

## PostgreSQL

- **O guia foi escrito no PGlite: sem workers paralelos, sem JIT e sem autovacuum.** Com os
  padrões de um servidor, planos dos exercícios saíam diferentes (`Gather Merge`, `Sort` extra,
  `Nested Loop` no lugar de `Hash Join`). Regra: `PostgresServer.configure()` aplica esses
  ajustes com `ALTER SYSTEM`, inclusive num servidor que já estava no ar.
- **`synchronous_commit = off` impede o VACUUM logo depois de um INSERT de marcar páginas como
  visíveis.** Sem o commit gravado no WAL, o hint bit não é posto, a página não fica all-visible,
  e um exercício de Index Only Scan falha. Regra: não usar commit assíncrono.
- **Escritas revertidas também incham as tabelas, e o planner estima linhas pelo tamanho do
  arquivo.** Depois de muitas correções, `clientes` tinha 3 páginas em vez de 1 e o plano trocava
  de algoritmo. Regra: corretores rodam em `loja_correcao`, trocado por uma cópia nova do modelo
  depois de cada correção (`DatabaseService.grade`). Rode todos os testes de um clique num `grade`.
- **LSNs gravados no setup do capítulo 22 vencem com a reciclagem do WAL.** Regra: depois de cada
  cópia do modelo, `refreshWALRanges` regrava a faixa; `wal_keep_size` segura os segmentos.
- **Copiar o modelo com a estratégia padrão (WAL_LOG) passa ~350 MB pelo WAL.** Regra:
  `STRATEGY FILE_COPY`, meio segundo.
- **Mudou o jeito de montar o modelo? Suba `StoreDatabase.buildVersion`.** O marcador no
  `COMMENT ON DATABASE` guarda versão e impressão digital do conteúdo; sem isso, o banco antigo
  continua valendo.

- **`ANALYZE;` sem tabela, no setup de um capítulo, reanalisa o banco inteiro.** Quinze setups
  terminavam assim, e o do capítulo 16 deixa de propósito uma tabela com estatísticas velhas: o
  setup seguinte as corrigia e o exercício c16-e23 aceitava a resposta vazia. Regra:
  `StoreDatabase.statements(ofSetup:schema:)` troca o `ANALYZE` nu por um que só passa pelo
  schema do capítulo e por `public`.
- **O texto de origem descreve o PGlite, não este servidor.** `standalone backend`, `fsync = off`,
  "sem lz4", "timeouts não disparam", "uma conexão só": tudo falso aqui. Regra: a troca é feita em
  `tools/native.mjs`, cada trecho com a contagem exata de ocorrências; confira o fato no servidor
  do app antes de escrever (`psql -h "~/Library/Application Support/SQLaFundo/run" -p 54318`), e
  rode `guideExamplesRunAsAnnounced`, que executa todos os exemplos.
- **Abrir o app e rodar `swift test` ao mesmo tempo derruba um dos dois.** Os dois chamam
  `prepare()`, que recria `loja_correcao` com `DROP DATABASE … WITH (FORCE)`. Regra: um de cada vez.
- **Um corretor que só olha o estado final aceita "não fazer nada" quando o setup já deixa o estado
  certo.** Regra: `guideChecksRejectDoingNothing` tenta, em todo exercício, o editor como veio, um
  `SELECT 1` e a solução sem a primeira linha.

- **O laboratório de concorrência muda `loja` de verdade (COMMIT).** Ele devolve os valores no fim
  do roteiro e ao recomeçar; ao sair do app, `AppDelegate.applicationShouldTerminate` espera esse
  restauro (no máximo 3 s) antes de parar o servidor. `willTerminate` não serve: é síncrono.

## Swift

- **`internal` é palavra reservada**: `if let internal = …` não compila.
- **`defer` que altera o valor devolvido não muda a cópia já devolvida.** Regra: ajustar antes do
  `return`.
- **O `actool` resolve caminhos relativos na pasta de outro processo.** Ele repassa o trabalho a
  um daemon compartilhado, e com outra sessão compilando ícone ao mesmo tempo o erro citava a
  pasta do parsers. Regra: `Icon/compile.sh` passa só caminhos absolutos e confere se o
  `Assets.car` saiu.

## Testar no app aberto

- Para abrir numa tela: `./build.sh run -route <rota>`. Rotas (`Navigation.swift`): `welcome`,
  `chapter:c01` … `chapter:c33`, `exercise:<id>` (os ids estão em `Resources/exercises.json`),
  `editor`, `plan`, `concurrency`, `schema`. Com `-anchor c01-3` (seção) ou `-anchor c01-e3`
  (exemplo, exercício ou pergunta) o capítulo rola até lá. `-appearance light|dark|light-hc|dark-hc`
  força a aparência; `-window 1160x680` abre no tamanho mínimo.
- `-test` mostra o que pedia clique, sem tocar no progresso do aluno (ele vai para um arquivo
  temporário): num exercício, `-test starter|solution|arquivo.sql` roda os testes; no editor,
  `-test run` executa; no lab de concorrência, `-test 4` anda quatro passos. As capturas do
  README saem assim, no escuro, com `-window 1440x900`, reduzidas para 1440 de largura.
- **A sequência de leitura não é a lista de capítulos.** Ela inclui o Plano e a Concorrência
  (⌘→ passa por eles), e a barra dizia "15 de 35" enquanto as Boas-vindas diziam 33. O "N de M"
  conta só capítulos.
- **Coluna de largura fixa numa tabela esmaga a coluna flexível na janela mínima.** Na árvore
  de planos o nome do nó virava "H…"; abaixo de 520 pt a barra de tempo sai e a coluna de
  linhas encolhe.
- **O mínimo da janela é a soma das colunas.** Barra lateral (ideal 260) + conteúdo (mínimo 560) +
  painel (ideal 340) = 1160. Com `minWidth: 1100` o SwiftUI não encolhia nada: empurrava 30 pt da
  barra lateral para fora da janela. Um `HStack` de controles com `.fixedSize()` mais largo que a
  coluna vaza para os dois lados; `ViewThatFits` com a versão empilhada resolve.
- A captura sai em 1x (1440×900 px) quando a janela está numa tela comum; não suponha Retina ao
  recortar.
- `swift test` sobe o PostgreSQL do app (o mesmo diretório de dados) e leva ~2,5 min, quase tudo
  nas correções de plano e nos exemplos do guia, cada uma numa cópia nova do banco.
- **O painel ficava fechado depois de passar pelas Boas-vindas.** O `isPresented` do
  `.inspector` é `showInspector && !welcome`, e ao entrar nas Boas-vindas o SwiftUI devolve
  `false` pelo `set`, que gravava a preferência. O `set` agora ignora o valor quando a rota é
  as Boas-vindas, lendo `nav.route` na hora: quem recebe o `false` é o binding criado antes da
  troca de tela, e um `let welcome` capturado ainda vale `false`. Só apareceu clicando (na VM);
  as capturas por argumento passavam `-showInspector` e escondiam o defeito.

- **Confira também com "Aumentar contraste" do sistema ligado**, não só com `-appearance
  light-hc`: o azul da seleção escurece e a borda suave de rolagem some. Ícones e selos com
  cor do app na barra lateral usam `rowTint`, que fica branco na linha selecionada
  (`backgroundProminence == .increased`).

- **No escuro com "Aumentar contraste"**, o sistema deixa texto e ícone da linha selecionada num
  azul-claro apagado. Todo rótulo de linha da barra lateral leva `whiteWhenSelected()`, e o
  ícone também: ele não herda o estilo do `Label`, nem obedece a `.tint`. Fora da seleção o
  modificador não mexe em nada, para a cor do sistema continuar valendo. Só se vê com o
  sistema da VM no escuro; `-appearance dark` sozinho mostra o mesmo defeito.

- **Erro de conteúdo do guia entra em `corrections`, em `tools/native.mjs`.** O HTML de origem
  fica como é; `adapt` aplica `adaptations` (PGlite → servidor) e depois `corrections` (fatos
  errados no original), cada trecho com a contagem exata. Antes de aceitar um achado de revisão,
  procure o trecho no HTML: dois "erros" eram só perda do conversor para texto (um `2¹⁴` e uma
  caixa de aviso).
- **`lc_time`, `lc_numeric` e `lc_monetary` vinham do locale da máquina do `initdb`.** O guia
  diz que os três são `C` (capítulos 3, 6 e 13); eram `en_US.UTF-8` aqui e seriam `pt_BR` em
  outro Mac. Regra: `configure()` fixa os três em `C`.
- **Revisão de conteúdo com muitos subagentes de uma vez estoura o limite de uso.** Um grupo de
  dois ou três capítulos por vez, perguntando antes do próximo.
