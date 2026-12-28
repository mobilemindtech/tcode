# tcode

Editor/console para avaliação rápida de código em várias linguagens, escrito em
Tcl/Tk. Não é uma IDE: é **um arquivo só** (`tcode.tcl`), sem dependências além
de Tcl/Tk 8.6 ou 9.x.

Inspirado no *groovyConsole*: editor em cima, saída da execução embaixo. O
código roda em um processo separado, então a interface não trava e a execução
pode ser interrompida a qualquer momento.

![tcode executando um programa Scala Native](screen.png)

> Internamente o programa se identifica como **qconsole** (versão 2.0): esse é
> o nome usado no arquivo de configuração e no diretório de linguagens do
> usuário.

## Recursos

- Destaque de sintaxe, números de linha, realce da linha atual e de pares de
  parênteses/chaves/colchetes
- Guias de coluna: linhas verticais nas colunas 80 e 120 (Exibir > Guias de
  coluna liga/desliga; Exibir > Colunas das guias… muda as colunas) e guias de
  indentação, uma por nível (Exibir > Guias de indentação)
- TODO, FIXME, XXX, HACK e BUG em comentários ficam destacados; Editar >
  Listar TODOs… (Ctrl+Shift+L) mostra todos e leva até a linha escolhida
- Parênteses coloridos por nível de aninhamento ("rainbow") em Scheme, Tcl e
  OCaml; os que ficam sem par (ou com o par trocado, ex.: `(]`) em vermelho
- Em Scheme, `define` e `lambda` aparecem como `λ` (só na tela: o arquivo não muda; a
  palavra sob o cursor volta a aparecer para edição). Exibir > Símbolos no
  lugar de palavras liga/desliga
- Abas: cada arquivo aberto tem a sua (com desfazer, cursor e linguagem
  próprios); ● marca alterações não salvas, o botão do meio fecha, o botão
  direito tem Fechar / Fechar as outras / Fechar as da esquerda / Fechar
  as da direita / Copiar caminho. Arraste uma aba para os lados para mudar
  a ordem. As abas são reabertas na próxima vez, na mesma ordem. Quando não
  cabem na barra, `‹ N` e `N ›` à direita mostram quantas estão escondidas de
  cada lado (o clique traz a próxima) e `▾` lista todas
- Aba de pré-visualização (como no Sublime): um clique num arquivo do painel
  lateral abre-o numa aba com o nome em itálico, que é reaproveitada pelo
  próximo arquivo. Vale também para o que é aberto por F12, Alt+←, Ctrl+P e
  pelos links da saída e do Markdown. Ela fica aberta ao ser alterada, com
  duplo clique na aba ou no arquivo, ou com Enter na árvore
- Editor dividido: Arquivo > Dividir à direita (Ctrl+\\) ou Dividir abaixo
  (Ctrl+|), ou Abrir à direita/abaixo no menu da aba, leva a aba para um
  segundo painel ao lado ou abaixo dos outros. O botão ⇅/⇆ do painel troca a
  orientação e ✕ (ou Ctrl+Shift+T) devolve a aba à barra. A divisão é
  reaberta na próxima vez
- Git: uma barra na margem marca as linhas novas, alteradas e removidas em
  relação ao HEAD; com o mouse sobre ela aparece o código antigo, com
  Reverter, Copiar e Comparar. No menu Git:
  - Comparar com o HEAD (Ctrl+Alt+D) e Comparar com arquivo… abrem a
    comparação lado a lado (ou um sobre o outro), com as diferenças coloridas,
    o trecho alterado dentro da linha destacado e uma faixa ligando os
    trechos correspondentes. F7/Shift+F7 andam entre as diferenças; » e « na
    margem levam um trecho para o resultado; "Tudo da esquerda/direita"
    aceita um lado inteiro. Alt+→ e Alt+← levam o trecho atual (da esquerda e
    da direita) e passam ao seguinte.
    São três quadros: os dois lados e, no meio, o resultado, que também pode
    ser alterado à mão. Ele começa com o que é comum aos dois, e cada diferença
    é uma linha laranja a trocar por um dos lados; as que ficarem sem escolha
    valem o texto atual. Aplicar (Ctrl+S) leva o resultado para a aba (que
    ainda precisa ser salva) ou para o arquivo. O botão Dois quadros tira o do
    meio: os trechos vão de um lado para o outro, e o que for levado para o
    HEAD vai, ao aplicar, para o index do git (como um `git add` só daqueles
    trechos).
    Ctrl+F procura em todos os quadros ou só em um, com Aa e regex;
    F3/Shift+F3 andam pelas ocorrências
  - Resolver conflitos… (Ctrl+Alt+M), num merge ou rebase com conflitos: nosso
    à esquerda, deles à direita e o resultado no meio, onde cada conflito é
    uma linha laranja a substituir com », « ou à mão; depois de aceitar um
    lado, + acrescenta o outro. Ao aplicar, os conflitos pendentes continuam
    com os marcadores do git no arquivo; sem nenhum pendente, o editor oferece
    salvar e fazer o `git add`
  - Histórico do arquivo (Ctrl+Alt+H, seguindo renomeações) e Histórico do
    repositório: lista de commits com filtro; para o commit escolhido, a
    mensagem e os arquivos alterados, com Comparar com o anterior, Comparar
    com o atual e Abrir esta versão
- Ir para arquivo (Ctrl+P ou Ctrl+Shift+N): lista os arquivos da pasta aberta filtrando
  enquanto se digita, com as letras na ordem (`mtcl` acha `main.tcl`); sem nada digitado,
  mostra as abas e os recentes. `nome:120` abre na linha 120, `pasta/nome` casa o caminho e
  `@nome` (ou Ctrl+Alt+N) procura nos nomes definidos (proc, def, função…) das abas e da
  pasta. Nome igual, começo do nome e arquivos abertos/recentes vêm primeiro.
- Procurar em arquivos (Ctrl+Shift+P): procura nas abas abertas e em todos os arquivos de
  texto da pasta, em segundo plano, com Aa (maiúsculas), Palavra inteira e regex, e um
  filtro de nomes (`*.tcl *.md`, `!*.min.js` exclui). Os resultados ficam agrupados por
  arquivo; ao selecionar um, o arquivo aparece embaixo num editor de verdade, já na linha e
  com o trecho selecionado, onde dá para editar e salvar (Ctrl+S) ali mesmo, com destaque,
  desfazer e os atalhos do editor. Se o arquivo já está aberto numa aba, a prévia usa essa
  mesma aba (alterações e desfazer compartilhados) e a devolve à barra ao mudar de arquivo;
  arquivo fechado abre só na prévia (se for alterado e não salvo, vira aba). Enter, duplo
  clique ou "Abrir na aba" leva para a barra de abas. Com "Substituir por", cada
  ocorrência ganha uma caixa e "Substituir marcados" troca só as marcadas (em regex, `&` e
  `\1`…`\9` na troca), do mesmo jeito que a renomeação: abas no buffer, os outros arquivos
  no disco, e Editar > Desfazer em arquivos volta.
- Renomear símbolo (Shift+F6, Editar > Renomear símbolo… ou menu de contexto): troca
  o nome no cursor em todas as abas abertas e arquivos da pasta (ou só no arquivo atual).
  Casa o nome inteiro segundo a regex de palavra da linguagem de cada arquivo, incluindo a
  última parte de nomes qualificados (`ns::nome`). Uma janela lista as ocorrências por
  arquivo, com prévia da linha antes/depois; cada ocorrência ou arquivo pode ser desmarcado
  (arquivos de outra linguagem começam desmarcados) e o duplo clique abre o local. Avisa se
  o novo nome é inválido ou se já existe uma definição com ele. Abas abertas mudam no buffer
  (Ctrl+Z desfaz, nada é salvo); os outros arquivos são gravados no disco. Editar > Desfazer
  em arquivos volta tudo o que não foi mexido depois.
- Ir para definição (F12 ou Ctrl+clique, Alt+← volta): com Ctrl
  pressionado, os nomes que têm definição ficam sublinhados. Procura nas abas abertas e nos
  arquivos da pasta aberta; com mais de uma definição, mostra um menu para
  escolher. Ao parar o mouse sobre um nome, uma dica mostra a linha da
  definição e os comentários logo acima dela (Exibir > Mostrar definição ao
  passar o mouse). As definições vêm das palavras `defWords` da linguagem
  (`proc`, `let rec`, `def`, `define`…) e das regexes `defPatterns`. Em Tcl e
  Scheme, nomes que não são do projeto são procurados nas bibliotecas
  instaladas (indexadas em segundo plano): os `proc`s do Tcl/Tk/tcllib (pelo
  nome completo, ex.: `tk::TextKeySelect`) com os comentários acima deles, e
  no Guile os procedimentos embutidos (`guile-procedures.txt`, com
  assinatura e documentação) e os `define` dos módulos, com a docstring
- Recolher/expandir blocos: com o mouse sobre a margem, uma seta aparece
  ao lado das linhas que abrem um bloco; o clique recolhe (a linha fica
  com `⋯`, que expande de novo ao ser clicado). Os blocos vêm da indentação
  (em Markdown, também dos títulos). Ctrl+Shift+[ / Ctrl+Shift+] recolhem o
  bloco do cursor e expandem o da linha; Exibir > Recolher tudo / Expandir
  tudo. Levar o cursor para dentro de um bloco recolhido (Ir para linha,
  Localizar, F12…) o expande
- Home vai ao primeiro caractere não branco da linha (de novo: coluna 0);
  Shift+Home seleciona até lá
- Indentação automática por linguagem, Tab/Shift+Tab em blocos, comentar e
  descomentar linhas, duplicar linha
- Fechamento automático de parênteses, colchetes, chaves e aspas; com texto
  selecionado, o par envolve a seleção
- Vários cursores no estilo Sublime: Ctrl+D seleciona a próxima ocorrência da
  seleção, Alt+F3 todas, Alt+clique, Ctrl+clique (fora de um nome com definição) ou
  Shift+Alt+↑/↓ adicionam cursores; o
  que for digitado vale para todos. Ctrl+C/Ctrl+X copiam/recortam o trecho
  selecionado de cada cursor (uma linha por cursor, como numa seleção em
  bloco) e Ctrl+V, com tantas linhas quanto cursores, cola uma em cada
- Autocompletar (Ctrl+Espaço, ou sozinho ao digitar 3 letras): sugere palavras
  do arquivo aberto, palavras-chave da linguagem e, com uma pasta aberta,
  palavras dos arquivos da pasta da mesma linguagem (indexados em segundo
  plano). ↑/↓ escolhem, Enter/Tab aceitam, Esc fecha; Editar > Sugerir ao
  digitar liga/desliga o modo automático
- Painel lateral com a árvore de arquivos de uma pasta (Arquivo > Abrir pasta,
  Ctrl+Shift+O; Ctrl+B mostra/esconde; `tcode pasta/` abre direto). Ao abrir
  outra pasta com algo aberto, pergunta se abre nesta janela (fechando os
  arquivos da pasta anterior) ou numa nova janela; Fechar pasta também fecha
  os arquivos dela
- Seletor de arquivo/pasta próprio (Abrir, Abrir pasta, Comparar com…):
  digitar filtra a lista (trecho do nome ou letras na ordem: `palp` acha
  `projeto_alpha`), ↑/↓ escolhem, Tab entra na pasta, Backspace com o filtro
  vazio sobe, Esc limpa o filtro; o campo de cima aceita um caminho digitado
- Terminal embutido (Exibir > Terminal, Ctrl+'): um xterm com as cores do
  editor, aberto na pasta do projeto, ao lado da saída ou no lugar dela
  (Exibir > Terminal ao lado / no lugar da saída). No modo "no lugar", a
  saída volta à frente ao executar. O teclado vai para o terminal enquanto o
  mouse estiver sobre ele; `exit` fecha o painel e ⟳ reinicia o shell.
  Exibir > Comando do terminal… troca o emulador (`%W` = id da janela onde
  ele é embutido, `%D` = pasta; ex.: `urxvt -embed %W -cd %D`, `st -w %W`).
  Requer X11 (no Wayland funciona via XWayland)
- Painel de arquivos: Exibir > Arquivos ocultos (.*) no painel mostra os
  arquivos que começam com `.`, e Exibir > Esconder no painel… define o que
  fica de fora (padrões glob pelo nome, como `.git build *.o`, ou com `/`,
  relativos à pasta aberta, como `project/target`)
- Comandos de projeto: um arquivo `.qconsole` na raiz do projeto define o que
  o Ctrl+Alt+R executa (ex.: `sbt run`); Ctrl+R continua executando o arquivo
  e Ctrl+Shift+R a seleção (veja abaixo)
- Localizar/substituir (com regex e diferenciação de maiúsculas), ir para linha
- Executar o arquivo inteiro ou só a seleção, com opções do interpretador e
  argumentos do programa configuráveis por linguagem
- Mensagens de erro clicáveis na saída: levam direto à linha (e coluna) do
  erro no editor
- Formatar código (Editar > Formatar código, Ctrl+Shift+F) e verificar código
  com um linter (Editar > Verificar código, F8), em segundo plano. Os
  problemas aparecem na saída com links e as linhas ficam marcadas no editor
  (erros em vermelho, avisos em amarelo). A formatação mexe só nas linhas que
  mudam e é desfeita com um Ctrl+Z (veja a tabela abaixo)
- Saída com cores ANSI, stderr, avisos e mensagens informativas destacados
- Markdown: destaque no editor e pré-visualização ao lado (Exibir >
  Pré-visualização do Markdown, Ctrl+Shift+M, ou Ctrl+R), atualizada ao
  digitar e acompanhando a rolagem do editor; duplo clique na
  pré-visualização leva à linha no editor. Ela pode ir para uma janela
  própria (botão ⇱ Janela no cabeçalho dela, ou Exibir > Pré-visualização
  em janela própria), que lembra posição e tamanho; ⇲ Acoplar a traz de
  volta para o lado do editor. A janela própria fica aberta ao trocar de
  aba ou fechar o arquivo (mostra o último Markdown até ser fechada). Com
  uma aba Markdown ativa, a barra de ferramentas mostra Texto / Dividido /
  Visualização: só o editor, editor e pré-visualização lado a lado, ou só a
  pré-visualização no lugar do editor (duplo clique nela volta a dividir e
  leva à linha). Para pesquisar no texto renderizado, clique
  na pré-visualização e use Ctrl+F (ou o botão 🔍 no cabeçalho): todas as
  ocorrências ficam destacadas, Enter/F3 vai para a próxima e Shift+Enter/
  Shift+F3 para a anterior. Arquivo > Exportar para HTML…
  (Ctrl+Shift+E) gera uma página completa (tema claro/escuro, código
  colorido com as cores do editor); Arquivo > Abrir no navegador mostra
  uma cópia temporária no navegador (veja abaixo)
- Detecção automática do interpretador e da versão instalada
- Modelos de código (Arquivo > Novo a partir de modelo)
- Arquivos recentes, tamanho de fonte, quebra de linha, geometria da janela e
  linguagem são lembrados entre sessões
- Tema escuro inspirado no Darcula
- Novas linguagens podem ser adicionadas por arquivos externos, sem mexer no
  script

## Linguagens embutidas

| Linguagem | Extensões | Interpretadores |
|-----------|-----------|-----------------|
| Tcl/Tk    | `.tcl .tk .tm .test` | `tclsh` (de preferência o da mesma instalação do `wish`) |
| Scala 3   | `.sc .scala` | `scala`, `scala-cli` |
| Groovy    | `.groovy .gvy .gy .gsh .gradle` | `groovy` (PATH, `GROOVY_HOME` ou SDKMAN) |
| Scheme (Chez), (Guile), (Kawa) | `.scm .ss .sls .sps .sld` | `scheme`/`petite`, `guile`, `kawa` |
| OCaml     | `.ml .mli .mlx` | `ocaml`, OxCaml (switch do opam) |
| Shell     | `.sh .bash .zsh .ksh` | `bash`, `sh`, `zsh`, `dash` |
| Markdown  | `.md .markdown .mkd .mdown` | — (Ctrl+R pré-visualiza) |

Em `lang/` (carregadas junto, sem mexer no script):

| Linguagem | Extensões | Interpretadores |
|-----------|-----------|-----------------|
| C         | `.c .h` | `gcc`, `clang` (compila com `-Wall -Wextra -g` e executa) |
| CSS       | `.css` | — |
| Go        | `.go` | `go run` (`go test -v` em `_test.go`) |
| GSP       | `.gsp` | — (Ctrl+R verifica) |
| HTML      | `.html .htm .xhtml .shtml` | — (Ctrl+R abre no navegador) |
| JavaScript | `.js .mjs .cjs` | `node` (PATH ou nvm) |
| JSON      | `.json .jsonc .geojson .webmanifest` | — (Ctrl+R verifica) |
| Pug       | `.pug .jade` | `pug` do pug-cli (Ctrl+R mostra o HTML gerado) |
| YAML      | `.yaml .yml` | — (Ctrl+R verifica) |

Detalhes por linguagem:

- **Tcl** — o script roda num wrapper que mostra o valor de retorno do script
  ("Resultado: …") e o `errorInfo` em caso de erro. Se o script criar janelas
  Tk, elas permanecem abertas até serem fechadas.
- **Scala 3** — detecta se o código é um script (`.sc`, instruções soltas) ou
  um fonte com `@main`/`def main`/`extends App` (`.scala`). Há modelos para
  JVM, Scala.js e Scala Native usando diretivas `//> using` do scala-cli.
- **Groovy** — destaque de GStrings (`${...}` e `$nome`), strings
  `"""`/`'''`, slashy (`~/re/`) e dollar-slashy (`$/.../$`), anotações e
  nomes de métodos declarados com tipo (`String nome(`), que também entram no
  F12. Cobre a sintaxe até o Groovy 6: `val`, `record`, `sealed`/`non-sealed`/
  `permits`, `switch` com `->`/`yield`, `async`/`await`. As palavras-chave
  contextuais só são destacadas em posição de palavra-chave (`def val = 5` e
  `record.a` continuam nomes comuns); em `val String s`, `s` é o nome definido.
  Na desestruturação (`def (a, b) = lista`, `val (int x, String s) = rec`,
  `def (x: a, y: b) = rec`, `def (h, *resto) = lista`) cada nome recebe a cor
  de definição e entra no F12. Na saída, a pilha de exceções aparece uma vez só (sem o registro
  duplicado do Groovy 6) e os quadros internos do Groovy/Java ficam em cinza.
  Fora do `PATH`, o `groovy` é procurado em `GROOVY_HOME` e no SDKMAN. Há
  modelos de script, de script com `@Grab` (dependências do Maven Central) e
  de classe com `main`. Se um `@Grab` não resolver, a saída aponta (com link)
  para a linha dele, e o relatório do Ivy fica em cinza.
  Em projetos Gradle (Grails 7+, ou qualquer projeto Groovy; `lang/groovy-gradle.tcl`),
  o autocompletar sugere as classes das dependências, da biblioteca do Java
  e do próprio projeto (`Gson  (com.google.gson)`); ao aceitar uma que ainda
  não está visível, o `import` entra em ordem entre os outros. Alt+Enter
  (Editar > Importar nome no cursor) importa o nome no cursor, com um menu se
  houver mais de um pacote. O classpath vem do próprio Gradle do projeto
  (`gradlew`, senão `gradle` no PATH, com o `.tcode-env`), rodado em segundo
  plano com um init script ao abrir o primeiro arquivo; o resultado fica em
  `~/.cache/qconsole/gradle/` e só é refeito quando `settings.gradle`,
  `build.gradle`, `gradle.properties` ou `gradle/libs.versions.toml` mudam
  (ou por Linguagem > Recarregar classpath (Gradle, Kawa)). Se o Gradle falhar, a
  barra de status aponta o `gradle.log` desse diretório.
  Depois de `x.` ou `Classe.` (`lang/groovy-members.tcl`), a lista traz os
  campos, propriedades (`getNome()` → `nome`) e métodos do tipo, com os
  herdados e os do GDK (`each`, `collect`, `findAll`…, inclusive os módulos de
  extensão dos jars), com parâmetros e tipo de retorno (`get(int)  Livro` numa
  `List<Livro>`). O tipo de `x` vem da declaração (`Tipo x`, `def x = new
  Tipo()`, `def x = expressão`), de campos e parâmetros, de literais, de
  cadeias (`a.b().c[0].`) e das convenções do Grails: `def livroService` é um
  `LivroService` do projeto (mesmo sem import), e `params`, `request`,
  `session`, `flash`… têm o tipo do Grails. As classes das dependências são
  lidas direto dos `.class` dos jars, sem JVM; a biblioteca do Java vem de um
  jar que o Gradle grava uma vez por versão no cache.
  A dica ao passar o mouse e o F12 sobre `x.metodo`, `Classe` e nomes de
  `import` mostram a documentação (Javadoc/Groovydoc) e abrem o código das
  dependências e do Java: depois do índice, o Gradle baixa os `-sources.jar`
  em segundo plano, e o `src.zip` do JDK é usado para as classes do Java; o
  arquivo é extraído para `~/.cache/qconsole/gradle/src/`. Numa chamada, a
  sobrecarga é escolhida pelo número e pelo tipo dos argumentos (argumentos
  nomeados, `render(view: 'x')`, contam como um `Map`).
  Convenções do Grails (`lang/groovy-grails.tcl`), com os métodos tirados dos
  próprios jars do projeto:
  - Domínios (`grails-app/domain` ou `@Entity`): `Livro.` traz os estáticos
    do GORM (`get`, `list`, `where`, `findAll`, `withTransaction`…, com o tipo
    do domínio no retorno) e os finders dinâmicos (`findByTitulo`,
    `findAllByTituloLike`, `countByAutorAndAno`…; Ctrl+Espaço continua um
    finder já começado); a instância traz `save`, `validate`, `errors`…,
    `id`, `version` e as propriedades de `hasMany` (`Set<Tipo>`),
    `belongsTo` e `hasOne`.
  - Controllers, interceptors e taglibs: os métodos e propriedades dos traits
    do Grails (`render`, `redirect`, `respond`, `params`, `session`, `out`…)
    aparecem ao digitar o nome (sem `this.`), com dica e F12.
  - `g.` (e outros namespaces, como o `static namespace = 'meu'` de uma
    TagLib do projeto) lista as tags das TagLibs; o F12 abre a tag.
- **Scheme** — Chez, Guile e Kawa aparecem separados no combo e no menu
  Linguagem: cada um tem o seu interpretador, o seu verificador e as suas
  palavras destacadas. A indentação no estilo Lisp e o formatador são os
  mesmos. Como os três usam `.scm`, ao abrir um arquivo a implementação vem de:
  1. cabeçalho do Emacs/Geiser na 1ª linha (ou na 2ª, depois de um shebang):
     `;; -*- mode: scheme; geiser-scheme: kawa -*-` (`chez`, `guile` ou
     `kawa`), ou o mesmo `geiser-scheme:` num bloco `Local Variables:` no fim;
  2. shebang: `#!/usr/bin/env guile`, `#!/usr/bin/env -S kawa`,
     `#!/usr/bin/scheme --script`;
  3. pistas no código: `(use-modules …)`/`(ice-9 …)` → Guile,
     `(chezscheme)` → Chez, `(kawa …)`, `define-simple-class`, `module-name`,
     `(import (class java.util …))` e as diretivas `;;> using` → Kawa;
  4. sem nada disso, a primeira instalada na ordem Chez, Guile, Kawa.

  Linguagem > Indicar implementação de Scheme no arquivo grava (ou atualiza) o
  cabeçalho com a implementação escolhida no combo. O vim não tem convenção
  para a implementação (só `ft=scheme`), por isso o padrão usado é o do Geiser.
  No Guile o código é compilado antes de rodar, para que os erros tragam linha
  e coluna. No Kawa são destacadas as formas próprias (`define-simple-class`,
  `define-alias`, `try-catch`, `#!optional`…), as continuações delimitadas de
  `(kawa continuations)` (`reset`, `shift`, `async`/`await`,
  `make-coroutine-generator`, `with-effect-handler`/`perform`…), o FFI de
  `(kawa foreign)` (`define-foreign-procedure`, `define-foreign-struct`,
  `foreign-ref`, `foreign-null`…) e a depuração (`trace`, `untrace`, `time`,
  `disassemble`). A pilha de exceções Java aponta para a linha do script, e os
  quadros internos (`gnu.`, `kawa.`, `java.`) e o relatório do `time` ficam em cinza.

  API Java no Kawa (`lang/scheme-kawa.tcl`, com as mesmas peças do Groovy, sem
  servidor de linguagem):
  - `dono:` abre os membros do tipo do dono, com parâmetros e retorno:
    `(sb:` (métodos), `(java.lang.Math:` e `(Classe:` (estáticos e `new`),
    `((sb:toString):`, `("abc":` (um `istring`), `obj:` fora de chamada
    (campos, propriedades e métodos). O tipo vem das anotações
    (`(define x ::ArrayList …)`, `(lambda (f ::java.io.File) …)`,
    `(let ((xs ::java.util.List[String] …)) …)`), dos construtores
    (`(java.lang.StringBuilder "a")`, `(Classe:new)`, `(make Classe)`,
    `(as Classe x)`), do retorno dos métodos e do `::Tipo` de retorno das
    funções do arquivo, dos campos de `define-simple-class` e de `this`.
    Os aliases do Kawa (`String`, `list`, `vector`, `integer`…) valem como as
    classes que representam.
  - `::` abre os tipos (primitivos, aliases do Kawa, `define-alias` e classes
    importadas; com um prefixo, também as classes do classpath). Nomes com
    maiúscula sugerem as classes do classpath (`ArrayList  (java.util)`) e,
    ao aceitar, o import entra no `(import (class java.util …))` do pacote ou
    num `(import (class pacote Nome))` novo depois do último import; Alt+Enter
    importa o nome no cursor. `java.util.Arr…` completa pacotes e nomes
    qualificados.
  - A dica e o F12 sobre `dono:metodo` (com a sobrecarga pelo número de
    argumentos), `Classe`, `java.util.Classe` e nomes do `(import (class …))`
    mostram o Javadoc e abrem o código: `src.zip` do JDK, `-sources.jar` das
    dependências e, para o Kawa compilado do próprio repositório
    (`<repo>/build/install/kawa`), os fontes Java do repositório.

  O classpath: num projeto Gradle (com o plugin do Kawa, que põe o `kawa.jar`
  no `compileClasspath`, ou não), o mesmo índice do Groovy. Fora dele, os jars
  do Kawa achado como interpretador (`lib/kawa.jar` e os `kawa-*.jar`), os do
  `CLASSPATH` (com o `.tcode-env`) e as diretivas do `bin/kawa` no começo do
  arquivo:

  ```scheme
  ;;> using dep com.google.code.gson:gson:2.11.0
  ;;> using repo https://repo.example.com/maven2
  ;;> using classpath lib/extra.jar
  ```

  As dependências são resolvidas pelo `lib/deps/kawa-deps.jar` do Kawa, no
  mesmo cache do `bin/kawa` (`~/.cache/kawa/deps`; uma resolve para os dois).
  Um pequeno programa Java (rodado pelo `java` do `JAVA_HOME` ou do PATH, em
  segundo plano) lê as classes dos jars e da biblioteca do Java para
  `~/.cache/qconsole/kawa/`, e depois procura os `-sources.jar` (no `~/.m2`,
  no cache do Gradle ou baixados dos repositórios; `KAWA_DEPS_OFFLINE=yes`
  não baixa). O índice é refeito quando as diretivas, os jars ou o
  `CLASSPATH` mudam, ou por Linguagem > Recarregar classpath (Gradle, Kawa).
- **Markdown** — o leitor embutido cobre o CommonMark usual e as extensões
  do GitHub mais comuns: títulos (`#` e sublinhados), ênfase, `código`,
  ~~riscado~~, listas (aninhadas, numeradas, de tarefas `- [ ]`), citações,
  blocos de código (```` ``` ```` com linguagem: as do tcode saem coloridas),
  tabelas com alinhamento, links (inclusive `[texto][ref]`, `<url>` e URLs
  soltas), imagens e HTML embutido (passado como está para o HTML
  exportado). Na pré-visualização, imagens locais PNG/GIF/SVG aparecem
  (reduzidas se forem largas); links externos abrem no navegador, links
  para arquivos abrem no editor e `#âncora` rola até o título. Enter
  continua listas e citações (num item vazio, encerra a lista).
- **Go** — com o arquivo salvo, `go run`/`go vet` rodam no pacote de verdade
  (com `go.mod`, `.`; sem, a lista dos arquivos do pacote) usando
  `-overlay` com o texto do editor, então alterações não salvas valem e os
  outros arquivos do pacote também. Uma pasta de scripts soltos (cada um com
  o seu `main`) roda só o arquivo. `_test.go` roda com `go test -v`. Tab
  indenta com tab, como o `gofmt`. Sem servidor de linguagem, lendo os
  fontes (cache por arquivo):
  - **F12 / Ctrl+clique** vai ao código, inclusive das bibliotecas:
    biblioteca padrão (`$GOROOT/src`), o próprio módulo, `vendor/`,
    `replace` para pasta local e dependências em `$GOMODCACHE` (versão do
    `require`; sem ela, a mais nova baixada). Funciona em `pacote.Nome`, em
    métodos e campos (`client.Do`, `resp.Body.Close`, `r.URL.Query().Get`),
    em métodos promovidos de tipos embutidos (`rw.ReadString` de um
    `bufio.ReadWriter` vai ao `*bufio.Reader`) e continua funcionando
    dentro do código da biblioteca aberto. O tipo das variáveis é deduzido
    do receptor, dos parâmetros, de `var x T`, `x := T{}`/`&T{}`, `new(T)`,
    `x := f()`/`a, err := pkg.F()` (tipo de retorno) e de cadeias de campos
    e chamadas, seguindo os imports de cada arquivo da biblioteca. Sem saber
    o tipo, oferece os métodos/campos com aquele nome no pacote atual e nos
    importados. `len`, `error`… vão ao `builtin.go`.
  - **Ctrl+F12 (Membros do tipo)**: no nome de um tipo ou de uma variável,
    lista campos e métodos (com os promovidos; de outro pacote, só os
    exportados) com a assinatura; escolher um vai até a definição.
  - **Dica**: assinatura e comentário de documentação; num tipo, os campos
    do struct (ou os métodos da interface) e a lista de métodos, com os
    promovidos; no nome do pacote, a documentação dele.
  - **Autocompletar**: digitar `.` depois de um pacote importado lista os
    nomes exportados; depois de uma variável ou cadeia de tipo conhecido
    (`r.URL.`), os campos e métodos.
  - **Import automático**: `.` depois de um pacote ainda não importado (da
    biblioteca padrão, do próprio módulo ou das dependências do `go.mod`)
    também lista os nomes, e aceitar um deles acrescenta o `import`; ao
    digitar o começo do nome de um pacote, a lista traz os não importados
    (`json  (encoding/json)`); Alt+Enter importa o pacote no cursor (com um
    menu quando há mais de um, como `rand`). O import entra como o
    `goimports` faria: no bloco `import (...)`, em ordem, com a biblioteca
    padrão separada das outras; um `import "x"` sozinho vira bloco.
  - Arquivos de outro sistema/arquitetura (`_windows.go`, `_arm64.go`…) são
    ignorados.
  - Destaque de verbos de `Printf` (`%d`, `%v`…) e escapes nas strings,
    `//go:` e nomes declarados em `func`, `func (r T)` e `type`.
  - "Não usada" ignora nomes exportados, `init` e `main`.
- **C** — Ctrl+R compila (`-Wall -Wextra -g`, `-I` da pasta do arquivo, as
  opções de Ctrl+E e `-lm`) e executa; erros e avisos viram links. Sem
  servidor de linguagem, lendo os fontes e os headers (cache por arquivo):
  - **F12 / Ctrl+clique e dica** entram nos headers incluídos — `#include
    "..."` (pasta do arquivo, `include/` e `src/` da pasta aberta) e
    `<...>` (diretórios do compilador, de `cc -E -v`), transitivamente — e
    nos outros `.c`/`.h` da pasta: `printf` mostra o protótipo do
    `stdio.h` com o comentário dele; `FILE`, `size_t`, structs, typedefs,
    enums e macros também.
  - **Campos de struct/union**: em `p->campo`, `x.campo` e cadeias
    (`b.next->center.x`, `f()->campo`, `v[i].campo`) o tipo vem da
    declaração mais próxima (local, parâmetro ou global), seguindo
    typedefs (inclusive de struct anônimo) e uniões anônimas.
    Autocompletar abre sozinho depois de `.` e `->`; Ctrl+F12 lista os
    campos (ou as constantes de um enum) e leva até eles.
  - **Dica de um tipo**: o corpo inteiro do struct/union/enum.
  - "Não usada" só julga funções e variáveis `static`.
- **JSON** — formatador e verificador embutidos (sem dependências): erros de
  sintaxe com linha/coluna, chaves repetidas (aviso), vírgula sobrando (erro
  no `.json`, aviso no `.jsonc`). Comentários `//` e `/* */` são aceitos e
  mantidos pelo formatador, que preserva a ordem das chaves e os números.
- **YAML** — destaque de chaves, âncoras/aliases (F12 em `*nome` vai ao
  `&nome`), tags, blocos `|`/`>` e constantes. O formatador embutido só
  reindenta (níveis de 2 espaços, `-   x` vira `- x`) e não toca no conteúdo
  dos blocos `|`/`>`.
- **HTML** — dentro de `<script>` e `<style>`, o destaque do JavaScript e do
  CSS (também em `style="..."` e `on*="..."`); `<script type="application/json">`
  como JSON e `type="text/x-template"` como HTML.
  - **Digitação**: o `>` de uma tag de abertura insere o fechamento depois
    do cursor; `</` completa o nome da tag aberta mais próxima e alinha a
    linha com ela; Enter entre `<div>|</div>` abre um bloco indentado; `<`
    sugere tags e, dentro de uma tag, as letras digitadas sugerem os
    atributos dela.
  - **F12/Ctrl+clique**: `href`/`src`/`action` abrem o arquivo
    (`pagina.html#x` vai ao `id="x"`); `href="#x"`, `for="x"` e `aria-*` vão
    ao `id="x"`; uma classe em `class="..."` vai às regras `.classe` do
    `<style>`, das folhas de estilo ligadas e das abertas; funções do
    `<script>` também.
  - Verificação embutida: tag não fechada ou fechada fora de ordem,
    fechamento sem abertura, `id` e atributo repetidos, comentário sem `-->`
    (elementos de fechamento opcional, como `<li>` e `<p>`, seguem as regras
    do HTML). Formatação embutida: reindenta pelas tags, sem quebrar linhas;
    o conteúdo de `<pre>`/`<textarea>` não muda e o de `<script>`/`<style>`,
    comentários e tags de várias linhas mantêm a indentação relativa.
  - Ctrl+R abre no navegador; com alterações não salvas, abre uma cópia
    temporária com `<base>` apontando para a pasta do arquivo (CSS, JS e
    imagens relativos continuam funcionando).
- **GSP** (Grails) — tudo do HTML, mais `${...}` e `<% %>` com o destaque do
  Groovy (também dentro de valores de atributos e de `<script>`), comentários
  `%{-- --}%` e `<%-- --%>`, sugestões das tags `g:`, `asset:` e `sec:` e
  dos atributos delas. F12 segue as convenções do Grails: `template="x"` vai
  ao `_x.gsp`; `controller="x"`/`action="y"` (também em
  `${createLink(controller: 'x', action: 'y')}`) ao controlador e à ação;
  `code="a.b"` às linhas dos `messages*.properties`; `<meta name="layout"
  content="x">` ao layout; `<asset:* src="...">` aos arquivos de
  `grails-app/assets`; `<prefixo:tag>` à definição na taglib. A
  formatação também indenta os blocos `<% if (...) { %>` … `<% } %>`.
- **Pug** — destaque de tags, `.classes`/`#ids`, atributos (valores como
  JavaScript), palavras-chave, linhas `-` e `=` (JavaScript), `#{...}` e
  `#[tag ...]`, blocos `script.`/`style.` (JavaScript/CSS) e comentários
  com o bloco indentado. F12 em `include`/`extends` abre o arquivo; em
  `+mixin`, vai à definição (também nos arquivos incluídos); em `block`, ao
  do layout. Verificação embutida: mistura de tab e espaço, indentação que
  não volta a um nível anterior, `(` e `#{` sem fechamento. Formatação
  embutida: níveis de 2 espaços (blocos de texto/código e atributos de várias
  linhas mantêm a posição relativa).
- **JavaScript** e **CSS** — usados também dentro do HTML/GSP/Pug. CSS tem
  formatador embutido (reindentação pelas chaves); F12 em `.classe`/`#id`
  nas folhas de estilo do projeto.
- **OCaml** — o runner OxCaml procura o toplevel no switch ativo do opam
  (`OPAM_SWITCH_PREFIX`) ou em `~/.opam/*ox*/bin/ocaml`.

### Formatação e linter

| Linguagem | Formatar (Ctrl+Shift+F) | Verificar (F8) |
|-----------|-------------------------|----------------|
| Tcl       | [`tclfmt`](https://github.com/nmoroze/tclint) | [`tclint`](https://github.com/nmoroze/tclint) |
| Scala 3   | `scala fmt` (scalafmt, baixado pelo Scala CLI) | `scala compile` com `-Wunused:imports,privates,locals -deprecation -feature` |
| Groovy    | `npm-groovy-lint --format`, com o `.groovylintrc*` do projeto ou o `lang/groovylintrc.json`, e o recuo refeito pelo editor (que formata só recuo e espaços se ele falhar); mesmas regras do plugin GroovySublime | `groovyc` (compila sem executar; em projeto Gradle, com o Groovy, as dependências e os módulos do projeto, ou só a sintaxe enquanto o classpath não está disponível); sem ele, `npm-groovy-lint` |
| Scheme (Guile) | embutido: reindentação no estilo do Emacs | `guild compile` com avisos de variável não usada/não definida, nº de argumentos, `format`… |
| Scheme (Chez)  | embutido: reindentação no estilo do Emacs | compilação sem executar: sintaxe, nº de argumentos e identificadores não definidos |
| Scheme (Kawa)  | embutido: reindentação no estilo do Emacs | `kawa -C` (compila sem executar) com avisos de variável não definida, código inalcançável, `void` usado… |
| OCaml / OxCaml | `ocamlformat` (ou `ocp-indent`, se não houver) | `ocamlc -c` com os avisos `:standard` do dune |
| C         | `clang-format` (com `.clang-format`, se houver); sem ele, embutido (reindentação pelas chaves) | o compilador com `-fsyntax-only -Wall -Wextra` |
| Go        | `goimports` (ou `gofmt`, que vem com o Go) | `go vet` (no pacote, com o texto não salvo) |
| JSON      | embutido | embutido |
| YAML      | `yamlfmt` ou `prettier`; sem eles, embutido (reindentação) | `yamllint`; sem ele, Python + PyYAML (sintaxe e chaves repetidas); sem Python, embutido |
| HTML      | `prettier`; sem ele, embutido (reindentação pelas tags) | `htmlhint`; sem ele, embutido |
| GSP       | embutido (reindentação pelas tags e blocos `<% { %>`) | embutido |
| Pug       | embutido (reindentação) | embutido |
| CSS       | `prettier`; sem ele, embutido (reindentação pelas chaves) | — |
| JavaScript | `prettier` | `node --check` (sintaxe) |

- O verificador de Scheme segue o interpretador escolhido (cada implementação tem o seu).
- Ao digitar `}`, o bloco que ela fecha é formatado na hora (recuo, espaços no
  fim da linha e, em Groovy, C e JavaScript, `if(x){` → `if (x) {`), sem
  ferramenta externa: Groovy, C, Go, JavaScript, CSS e JSON (chave
  `closeFormat` da linguagem). Texto em strings não muda, menos o recuo de SQL em
  `'''` ou `"""` no Groovy. Ctrl+Z desfaz só a formatação; desliga em Editar >
  Formatar o bloco ao fechar }
- Enquanto um formatador externo roda, o aviso "Formatando…" aparece no canto do
  editor
- Editar > Formatar ao salvar (por linguagem, desligado por padrão) formata
  o arquivo a cada salvamento. O formatador embutido do Scheme roda antes de
  gravar; as ferramentas externas rodam em segundo plano depois do Ctrl+S e
  o arquivo é salvo de novo se algo mudar. Se a ferramenta der erro, o
  arquivo fica salvo como estava.
- `tclint.toml`/`.tclint`, `.scalafmt.conf`, `.ocamlformat` e
  `.groovylintrc.json` são procurados
  da pasta do arquivo para cima e passados à ferramenta. Sem `.ocamlformat`,
  o `ocamlformat` usa o perfil padrão.
- Em OCaml, as ferramentas são procuradas primeiro na pasta do interpretador
  escolhido (o switch do opam, no caso do OxCaml) e depois no `PATH`. O
  `ocamlc -c` recebe `-I <pasta do arquivo>` e, das opções do interpretador,
  só `-I`, `-w`, `-alert`, `-open`, `-ppx`, `-rectypes`, `-extension`… (não os
  `.cma`).
- As opções do interpretador (Ctrl+E) valem também para `scala compile` e
  para o Chez; no `guild`, só `-L`, `-x`, `--r6rs` e `--r7rs`; no `kawa -C`,
  só `--r7rs`, `--scheme` e `--[no-]full-tailcalls`.
- `tclint`/`tclfmt`: `pip install tclint`. Para usar outro executável, defina
  `exe.<nome>.<linguagem>` em `~/.qconsolerc` (ex.: `exe.tclint.tcl`).

## Uso

```sh
wish tcode.tcl ?-lang tcl|scala|scheme|scheme-chez|scheme-guile|scheme-kawa|ocaml|shell|c|go|json|yaml|html|gsp|pug|javascript|css? ?arquivo?
```

Ou, com permissão de execução:

```sh
./tcode.tcl exemplo.scm
```

O script `launcher` abre o editor solto do terminal, com as variáveis do
`.zshrc`. Elas ficam em `~/.cache/qconsole/zshrc-env.zsh` (só o dono lê), refeito
em segundo plano a cada abertura, ou antes de abrir se o `.zshrc` tiver mudado.

Sem `-lang`, a linguagem é escolhida pela extensão do arquivo; sem arquivo, é
usada a última linguagem da sessão anterior.

Se o interpretador não for encontrado no `PATH`, indique o executável em
**Executar > Opções de execução** (Ctrl+E). Na mesma janela é possível escolher
o interpretador, as opções passadas a ele e os argumentos do programa.

## Atalhos de teclado

| Atalho | Ação |
|--------|------|
| Ctrl+R / Ctrl+Enter | Executar o arquivo |
| Ctrl+Shift+R | Executar seleção |
| Ctrl+Alt+R | Executar o comando do projeto (`.qconsole`) |
| Ctrl+Shift+O | Abrir pasta |
| Ctrl+B | Mostrar/esconder o painel de arquivos |
| Ctrl+Shift+M | Mostrar/esconder a pré-visualização do Markdown |
| Ctrl+Shift+E | Exportar Markdown para HTML |
| Ctrl+' / Ctrl+` | Mostrar/esconder o terminal |
| Ctrl+Break | Interromper execução |
| Ctrl+W | Limpar saída |
| Ctrl+E | Opções de execução |
| Ctrl+N / Ctrl+O / Ctrl+S | Novo / Abrir / Salvar |
| Ctrl+Shift+S | Salvar como |
| Ctrl+F4 | Fechar aba |
| Ctrl+Tab / Ctrl+PgDn | Próxima aba |
| Ctrl+Shift+Tab / Ctrl+PgUp | Aba anterior |
| Ctrl+Shift+T | Desacoplar / acoplar aba (também junta a divisão) |
| Ctrl+\\ / Ctrl+\| | Dividir o editor: ao lado / abaixo |
| Ctrl+Alt+D | Comparar com o HEAD |
| Ctrl+Alt+H | Histórico do arquivo |
| F7 / Shift+F7 | Próxima / anterior diferença (na comparação) |
| Alt+→ / Alt+← | Levar a diferença da esquerda / da direita (na comparação) |
| Ctrl+Alt+M | Resolver conflitos do git |
| Ctrl+Q | Sair |
| Ctrl+Z / Ctrl+Y | Desfazer / Refazer |
| Ctrl+F / Ctrl+H | Localizar / Substituir |
| F3 / Shift+F3 | Próximo / Anterior |
| Ctrl+G / Ctrl+L | Ir para linha |
| Ctrl+Shift+L | Listar TODOs/FIXMEs do arquivo |
| F12 / Alt+← | Ir para definição / Voltar |
| Ctrl+F12 | Membros do tipo (campos e métodos; Go e C) |
| Shift+F6 | Renomear símbolo em todos os arquivos |
| Ctrl+P / Ctrl+Shift+N | Ir para arquivo (`nome:linha`, `@símbolo`) |
| Ctrl+Alt+N | Ir para símbolo |
| Ctrl+Shift+P | Procurar / substituir em arquivos |
| Alt+letra sublinhada / F10 | Abrir menu da barra (com o menu aberto, a letra sublinhada escolhe o item) |
| Ctrl+D | Selecionar palavra / próxima ocorrência (vários cursores) |
| Alt+F3 | Selecionar todas as ocorrências |
| Ctrl+clique | Ir para definição (com Ctrl, o nome que tem definição fica sublinhado); fora de um nome assim, adicionar cursor |
| Alt+clique | Adicionar cursor |
| Shift+Alt+↑ / Shift+Alt+↓ | Adicionar cursor na linha acima / abaixo |
| Esc | Voltar a um cursor só |
| Ctrl+Shift+D | Duplicar linha |
| Ctrl+Shift+↑ / ↓ | Mover linha (ou seleção) para cima / baixo |
| Ctrl+Shift+[ / Ctrl+Shift+] | Recolher o bloco do cursor / expandir o da linha |
| Ctrl+/ | Comentar/descomentar linhas |
| Ctrl+Shift+U / Ctrl+U | Maiúsculas / minúsculas (seleção ou palavra do cursor) |
| Ctrl+Shift+F | Formatar código |
| F8 | Verificar código (linter) |
| Ctrl+Espaço | Completar palavra |
| Tab / Shift+Tab | Indentar / Desindentar |
| Ctrl++ / Ctrl+- / Ctrl+0 | Aumentar / diminuir / restaurar fonte |

## Comandos de projeto (`.qconsole`)

Um arquivo `.qconsole` na raiz do projeto lista comandos, um por linha, no
formato `nome {comando}`. Linhas começando com `#` são comentários:

```tcl
# projeto sbt
run   {sbt run}
test  {sbt test}
build {sbt compile}
```

- **Ctrl+Alt+R** executa o primeiro comando (sem `.qconsole`, executa o
  arquivo). Os outros ficam em Executar > Comandos do projeto.
- **Ctrl+R** continua executando o arquivo atual e **Ctrl+Shift+R** a
  seleção.
- O arquivo é procurado subindo a partir da pasta do arquivo aberto (e da
  pasta aberta no painel lateral).
- Os comandos rodam com `sh -c` na pasta do `.qconsole`. `%F` vira o arquivo
  aberto no editor e `%R` a raiz do projeto.
- O arquivo aberto é salvo antes de executar. Referências `arquivo:linha:coluna`
  na saída (erros do sbt/scalac, por exemplo) viram links.
- Executar > Editar comandos do projeto abre o `.qconsole`, ou cria um modelo
  (com comandos sbt se houver `build.sbt`, make se houver `Makefile`).

## Variáveis de ambiente do repositório (`.tcode-env`)

Se existir um `.tcode-env` (procurado subindo a partir da pasta do arquivo,
como o `.qconsole`), ele é lido antes de cada execução — arquivo, seleção,
comandos do projeto, linter, formatador, terminal embutido e detecção de
versão — e as variáveis valem só para esses processos (o ambiente do editor
é restaurado em seguida). O `PATH` definido nele também é usado para
encontrar os executáveis.

O arquivo é um script `sh`, executado na pasta onde ele está com `set -a`
(toda atribuição é exportada), então vale o que vale no shell: `` `pwd` ``,
`$(...)`, `${VAR:-padrão}`, `if`... O resultado fica guardado até o arquivo
mudar; erros aparecem na barra de status. (No Windows, sem `sh`, só é aceito
`NOME=valor` com `$VAR` e aspas.)

```sh
# comentário
JAVA_HOME=/opt/jdk-21
export PATH=$JAVA_HOME/bin:$PATH
export CHEZSCHEMELIBDIRS=$CHEZSCHEMELIBDIRS:`pwd`/lib
```

## Configuração

As preferências ficam em `~/.qconsolerc` (um dicionário Tcl, gravado ao sair).
Opções de execução são guardadas por linguagem.

## Adicionando linguagens

Arquivos `*.tcl` nestes diretórios são carregados na inicialização:

- `<diretório do tcode.tcl>/lang/`
- `~/.config/qconsole/lang/`

Um arquivo pode definir uma linguagem nova ou redefinir uma embutida. Exemplo
para Lua:

```tcl
qc::language lua {
    name     Lua
    ext      {.lua}
    comment  --                  ;# prefixo de comentário (Ctrl+/)
    indent   2
    tokens {                     ;# ordem = prioridade em empates
        comment {--[^\n]*}       ;# regex ARE, sem grupos de captura...
        string  {"(?:[^"\\\n]|\\.)*"?}
        number  {\m[0-9]+(?:\.[0-9]+)?\M}
        word    {[A-Za-z_][A-Za-z0-9_]*}   ;# "word": classificado por "words"
        brace   {[][(){}]}
    }                            ;# ...ou com UM grupo: só ele é colorido
    words    { keyword {local function end if then else return} }
    defWords {function}          ;# a palavra seguinte recebe a tag defname
    indentAfter {(?:\mthen|\mdo|\mfunction\M.*\)|\{)\s*$}
    runners {
        {name lua exe {lua5.4 lua} args {%O %F %A} version {-v}
         versionRe {Lua ([0-9.]+)}}
    }
    errPatterns {{%F:([0-9]+):}} ;# grupo 1 = linha, grupo 2 = coluna
}
```

Nos `args` do runner:

| Marcador | Significado |
|----------|-------------|
| `%F` | arquivo a executar |
| `%W` | wrapper (chave `wrapper` do runner) |
| `%O` | opções do interpretador definidas pelo usuário |
| `%A` | argumentos do programa |
| `%--A` | `-- args`, se houver argumentos |

Outras chaves aceitas: `capType`, `numberWord`, `sub`, `styles`, `commentRe`,
`commentEnd`, `dedentChars`, `autoPairs`, `defThroughBrace`, `col0`, `infoRe`, `warnRe`,
`grayInfo`, `rainbow` (1 = parênteses coloridos por nível), `pretty` (palavra →
símbolo exibido no lugar dela, ex.: `{define λ}`), `useTabs` (1 = indenta com
tab), `runHint`, `embed` (tokens com outra linguagem dentro, coloridos pelo
hook `embed`, como `<script>` no HTML), `acTrigger` (regex do texto antes do
cursor que abre os membros do hook `acMembers` na hora; padrão: depois de `.`
e `->`) (veja `langDefaults` no código).

Hooks opcionais podem ser definidos como procs em `::qc::lang::<id>::` —
`init`, `wordTag`, `prepare`, `defaultExt`, `newlineIndent`, `stderrLine`,
`findExe`, `reformat` (formatador embutido: texto → texto; usado também quando
nenhum formatador externo está instalado), `lint` (verificador embutido: texto →
lista `{linha coluna mensagem aviso?}`), `run` (substitui a execução, como no
Markdown), `command` (ajusta a linha de comando da execução/ferramenta),
`defsAt`, `sigMore`, `tipExtra`, `acMembers`, `unusedSkip` (F12, dica,
autocompletar e "não usada" sob medida; veja `lang/go.tcl`), `acMore`
(sugestões extras `{rótulo palavra ação}`: o rótulo aparece na lista, a
palavra é inserida e a ação roda no mesmo desfazer), `importName`
(Alt+Enter), `tabActive` (a aba ficou ativa ou recebeu um arquivo; veja
`lang/groovy-gradle.tcl`), `embed`
(token → faixas `{tag início fim}`; `qc::embedLex <linguagem> <texto>` dá as
de outra linguagem) e `charTyped` (reage ao caractere digitado, como fechar
tags; veja `lang/html.tcl`) (as linguagens
embutidas e as de `lang/` servem de exemplo).

Formatadores e linters externos ficam nas chaves `formatters` e `linters`, com
o mesmo formato dos runners (a descrição completa das chaves está no código,
na seção "Verificação (linter) e formatação"):

```tcl
    linters {
        {name luacheck exe {luacheck} args {--formatter plain %F}
         errPatterns {{%F:([0-9]+):([0-9]+):}} tag warn}
    }
    formatters {
        {name stylua exe {stylua} args {%F} output inplace}
    }
```

Modelos de código são registrados com `qc::template`:

```tcl
qc::template lua "Olá" {print("olá, mundo")}
```

Tags de cor disponíveis: `keyword`, `defname`, `type`, `string`, `comment`,
`number`, `var`, `interp`, `option`, `annot`, `brace`, `directive`, `builtin`,
`constant`, `symbol`. A chave `styles` permite definir novas.

Erros ao carregar arquivos de linguagem aparecem na saída ao iniciar e em
**Ajuda > Sobre**.

## Requisitos

- Tcl/Tk 8.6 ou 9.x
- Os interpretadores das linguagens que você quiser executar
- Opcional: o pacote `Thread` do Tcl. Com ele, a pasta aberta é indexada fora da
  thread da janela, que não trava com arquivos grandes
