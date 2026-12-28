#!/usr/bin/env wish
# qconsole.tcl -- editor/console para avaliação rápida de código em várias
# linguagens (Tcl, Scala 3, Scheme...). Não é uma IDE: é um arquivo só, sem
# dependências além de Tcl/Tk 8.6 ou 9.x.
#
# Inspirado no groovyConsole: editor em cima, saída da execução embaixo. O
# código roda em um processo separado (a interface não trava e a execução
# pode ser interrompida).
#
# Uso: wish qconsole.tcl ?-lang tcl|scala|scheme|scheme-kawa|html|...? ?arquivo?
#
# ---------------------------------------------------------------------------
# Definição de linguagens
# ---------------------------------------------------------------------------
# As linguagens embutidas estão no fim deste arquivo. Outras podem ser
# adicionadas em arquivos *.tcl nos diretórios
#     <diretório deste script>/lang/      ~/.config/qconsole/lang/
# com o mesmo formato (um arquivo pode também redefinir uma embutida):
#
#   qc::language lua {
#       name     Lua
#       ext      {.lua}
#       comment  --                  ;# prefixo de comentário (Ctrl+/)
#       indent   2
#       tokens {                     ;# ordem = prioridade em empates
#           comment {--[^\n]*}       ;# regex ARE, sem grupos de captura...
#           string  {"(?:[^"\\\n]|\\.)*"?}
#           number  {\m[0-9]+(?:\.[0-9]+)?\M}
#           word    {[A-Za-z_][A-Za-z0-9_]*}   ;# "word": classificado abaixo
#           brace   {[][(){}]}
#       }                            ;# ...ou com UM grupo: só ele é colorido
#       words    { keyword {local function end if then else return} }
#       defWords {function}          ;# a palavra seguinte recebe a tag defname
#       indentAfter {(?:\mthen|\mdo|\mfunction\M.*\)|\{)\s*$}
#       runners {
#           {name lua exe {lua5.4 lua} args {%O %F %A} version {-v}
#            versionRe {Lua ([0-9.]+)}}
#       }
#       errPatterns {{%F:([0-9]+):}} ;# grupo 1 = linha, grupo 2 = coluna
#   }
#
# Nos args do runner: %F arquivo, %W wrapper (chave "wrapper" do runner),
# %O opções do usuário, %A argumentos do programa, %--A "-- args" se houver.
# Outras chaves: capType, numberWord, sub, styles, commentRe, dedentChars,
# autoPairs (pares fechados automaticamente, ex.: {() [] \"\"}),
# defThroughBrace, col0, infoRe, warnRe, grayInfo, quoteAtWordStart (1 = o
# token string só começa no início de uma palavra, como no Tcl: depois de
# espaço, "[", "{" ou ";"), rainbow (1 = parênteses
# coloridos por nível de aninhamento; ver qc::rainbow), defPatterns (regexes
# extras de definição para o F12, com UM grupo = o nome; as palavras de
# defWords já geram uma), defWordsRe (substitui essa regex gerada pelas
# defWords: %W = alternativas das defWords, %N = regex de palavra; UM grupo), docString (1 = string logo após a assinatura é
# documentação, como em Scheme), pretty (palavra -> símbolo exibido no lugar
# dela, ex.: {define λ}; o texto não muda), linters e formatters
# (ferramentas externas; ver "Verificação (linter) e formatação"), useTabs
# (1 = indenta com tab, como o gofmt), runHint (texto na barra de status
# quando o hook run substitui a execução), embed (tokens com outra
# linguagem dentro, coloridos pelo hook embed), acTrigger (regex do texto
# antes do cursor que abre os membros do hook acMembers na hora) (ver
# langDefaults).
# Hooks opcionais: procs em ::qc::lang::<id>:: -- init, wordTag, prepare,
# defaultExt, newlineIndent, stderrLine, findExe, reformat (formatador
# embutido; também usado quando nenhum formatador externo está instalado),
# lint (verificador embutido: texto -> {linha coluna mensagem aviso?}),
# run (substitui a execução: Markdown), command (ajusta a linha de comando
# da execução/ferramenta), defsAt (definições pelo contexto do nome no
# editor), defsExtra, sigMore (estende a assinatura da dica), tipExtra
# (linhas a mais na dica), acMembers (membros sugeridos depois de "x."),
# acMore (sugestões extras com rótulo e ação ao aceitar, ex.: classes com
# import automático), importName (Alt+Enter: importa o nome no cursor),
# tabActive (a aba ficou ativa), importFiles, unusedSkip, apiSources,
# apiParse, defQual (ver as embutidas e lang/go.tcl; as três últimas
# montam o índice de biblioteca usado na
# dica e no F12), embed (tag texto -> {{tag início fim} ...}; qc::embedLex
# colore com outra linguagem), charTyped (caractere digitado; 1 = tratado;
# ver lang/html.tcl).
# Tags de cor disponíveis: veja qc::S; "styles" define novas.

package require Tk 8.6-

namespace eval qc {
    variable version 2.0
    variable scriptPath [file normalize [info script]]
    variable ed "" ;# editor da aba ativa
    variable dockCur "" ;# aba exibida na janela principal (pode não ser a ativa)
    variable tabs {} ;# editores abertos (um widget text por aba), em ordem
    variable TB ;# TB(<editor>,file|lang|hltags): estado de cada aba
    array set TB {}
    variable tabSeq 0
    variable con "" ;# console de saída
    variable gut "" ;# canvas com números de linha
    variable file "" ;# arquivo atual ("" = sem nome)
    variable status ""
    variable lncol ""
    variable folderName ""
    variable interp ""
    variable hlAfter ""
    variable gutPending 0
    variable curPending 0
    variable btnDown 0
    variable occPending 0
    variable linkSeq 0
    variable foldSeq 0 ;# tags fold:N dos blocos recolhidos
    variable mcur {} ;# ids dos cursores extras (multi-cursor)
    variable mseq 0
    variable mlast "" ;# último cursor adicionado com Ctrl+D
    variable mword "" ;# seleção criada pelo Ctrl+D sem seleção (busca palavras inteiras)
    variable mapplying 0
    variable mid "" ;# cursor em edição dentro de multiApply
    variable mpart ;# paste: texto de cada cursor
    variable mcol 0 ;# coluna usada pelo Shift+Alt+↑/↓
    variable atomicDepth 0
    variable langs {} ;# ids das linguagens, em ordem de registro
    variable L ;# L(<id>) = dicionário da linguagem
    array set L {}
    variable lang "" ;# linguagem corrente
    variable langName ""
    variable H ;# dados compilados da linguagem corrente
    array set H {tags {}}
    variable inited {}
    variable V ;# versões detectadas: V(<lang>,<runner>)
    array set V {}
    variable loadErrors {}
    variable R ;# estado da execução corrente
    array set R {}
    variable find
    array set find {pat "" rep "" case 0 regex 0}
    variable cfg
    array set cfg {
        fontsize 11 wrap 0 autoclear 1 recent {} geometry 1100x800
        lastdir "" lang "" folder "" sidebar 0 sidew 240 autocomp 1
        terminal 0 termpos side termcmd "" tabs {} tabcur "" tabpv "" hoverdef 1 closefmt 1
        pretty 1 mdpreview 1 mdonly 0 mdw 0 mdsep 0 mdgeom {} recentdirs {} floats {} saverun 0 unused 1 gitmarks 1
        split {} difforient horizontal diffws 0 diffmid 1
        rulers {80 120} rulerson 1 indentguides 1
        treehidden 1 treehide {.git .hg .svn .DS_Store __pycache__ node_modules build target dist _build}
        theme darcula
    }
    variable T ;# terminal embutido: T(chan), T(pid), T(shown)
    array set T {}
    # Paleta escura (inspirada no Darcula; editor igual ao Emacs timu-macos)
    variable C
    array set C {
        ui       #202125   uifg     #bbbbbb   uiactive #393939
        field    #222327   border   #222327   trough   #1c1d20
        accent   #4b6eaf   sel      #214283   thumb    #3e4046
        edbg     #222327   edfg     #ffffff   caret    #e0e0e0
        gutbg    #222327   gutfg    #b3b3b3   gutcur   #ffffff
        curline  #3e3e3e   found    #32593d   bmatch   #3b514d
        bbad     #7a2e2e   errline  #52302f   warnline #49442c
        conbg    #1e1f22   confg    #c8c8c8
        stderr   #ff6b68   warn     #e0c46c   info     #6f7f8f
        result   #8fbf6a   thumbact #64666d   ruler    #3a3b40
        indguide #34353a   indguideact #6b6d74   occ #2f3e58
        unused   #6c6c6c
        gitadd   #5f8f4a   gitmod   #4a7ab0   gitdel   #8c8c8c
        gitold   #3a2c2c
    }
    # Tags de destaque de sintaxe: cor e estilo (B negrito, I itálico)
    variable S {
        keyword   {#cc7832 B}   defname   {#ffc66d B}   type      {#6fafbd {}}
        string    {#6a8759 {}}  comment   {#808080 I}   number    {#6897bb {}}
        var       {#9876aa {}}  interp    {#9876aa {}}  option    {#bbb529 {}}
        annot     {#bbb529 {}}  brace     {#d0a86a {}}  directive {#629755 I}
        builtin   {#ffc66d {}}  constant  {#6897bb B}   symbol    {#9876aa {}}
        todo      {#a8c023 BI}
    }
    # Cores dos parênteses por nível (linguagens com "rainbow 1")
    variable rainbow {#d0a86a #c586c0 #4fb3d9 #8fbf6a #e07b53 #9b9bf5}
    variable langDefaults {
        name ? ext {} comment "#" commentEnd "" commentRe "" indent 4 tokens {} words {}
        defWords {} defTag defname defThroughBrace 0 capType "" numberWord ""
        closeFormat "" sub {} styles {} indentAfter {[\{\[\(]\s*$} dedentChars "\}\)\]"
        runners {} errPatterns {} col0 0 infoRe "" warnRe "" grayInfo 0
        templates {} autoPairs {() [] \{\} \"\" ''} rainbow 0 defPatterns {}
        docString 0 pretty {} linters {} formatters {} defWordsRe ""
        quoteAtWordStart 0 useTabs 0 runHint "" embed {} acTrigger {(?:\.|->)$}
    }
    namespace eval lang {}
}

# ---------------------------------------------------------------------------
# Registro de linguagens
# ---------------------------------------------------------------------------

proc qc::language {id def} {
    variable langs
    variable L
    variable langDefaults
    if {$id ni $langs} {lappend langs $id}
    set L($id) [dict merge $langDefaults $def]
    namespace eval ::qc::lang::$id {}
}

# Modelo de código para Arquivo > Novo a partir de modelo. @VERSION@ é
# trocado pela versão detectada do interpretador.
proc qc::template {id label text} {
    variable L
    dict set L($id) templates $label $text
}

proc qc::ldict {{id ""}} {
    if {$id eq ""} {set id $::qc::lang}
    return $::qc::L($id)
}

proc qc::lget {key {id ""}} {
    return [dict get [ldict $id] $key]
}

proc qc::hook {name {id ""}} {
    if {$id eq ""} {set id $::qc::lang}
    set p ::qc::lang::${id}::$name
    return [expr {[info commands $p] ne "" ? $p : ""}]
}

proc qc::loadLanguageFiles {} {
    variable loadErrors
    set dirs [list [file join [file dirname $::qc::scriptPath] lang] \
        [file join [homeDir] .config qconsole lang]]
    foreach d $dirs {
        foreach f [lsort [glob -nocomplain -directory $d *.tcl]] {
            if {[catch {uplevel #0 [list source -encoding utf-8 $f]} err]} {
                lappend loadErrors "$f: $err"
            }
        }
    }
}

# ---------------------------------------------------------------------------
# Utilitários
# ---------------------------------------------------------------------------

proc qc::homeDir {} {
    if {![catch {file home} h]} {return $h}
    foreach v {HOME USERPROFILE} {
        if {[info exists ::env($v)]} {return $::env($v)}
    }
    return [pwd]
}

proc qc::tmpDir {} {
    variable tmpdir
    if {[info exists tmpdir] && [file isdirectory $tmpdir]} {return $tmpdir}
    if {![catch {file tempdir} d]} {return [set tmpdir $d]}
    set base /tmp
    foreach v {TMPDIR TEMP TMP} {
        if {[info exists ::env($v)]} {set base $::env($v); break}
    }
    set tmpdir [file join $base qconsole-[pid]-[clock clicks]]
    file mkdir $tmpdir
    return $tmpdir
}

proc qc::setEncoding {chan} {
    fconfigure $chan -encoding utf-8
    catch {fconfigure $chan -profile replace} ;# Tcl 9
}

proc qc::readFile {path} {
    set f [open $path r]
    setEncoding $f
    set data [read $f]
    close $f
    return $data
}

proc qc::writeFile {path data} {
    set f [open $path w]
    setEncoding $f
    puts -nonewline $f $data
    close $f
}

proc qc::reQuote {s} {
    return [regsub -all {[][\\{}()*+?.^$|]} $s {\\&}]
}

# Converte uma string de opções em lista (aceita sintaxe de lista Tcl para
# argumentos com espaços; senão divide nos espaços).
proc qc::splitArgs {s} {
    if {[catch {llength $s}]} {return [regexp -all -inline {\S+} $s]}
    return $s
}

proc qc::stripAnsi {s} {
    return [regsub -all {\x1b\[[0-9;?]*[A-Za-z]} $s ""]
}

proc qc::pickFont {} {
    set fams [font families]
    foreach f {"Adwaita Mono" "JetBrains Mono" "Fira Code" "Source Code Pro" "Cascadia Code"
               "Hack" "DejaVu Sans Mono" "Liberation Mono" "Consolas" "Menlo"
               "Monaco" "Courier New"} {
        if {[lsearch -nocase -exact $fams $f] >= 0} {return $f}
    }
    return [font actual TkFixedFont -family]
}

# Configurações por linguagem ficam em cfg(<chave>.<lang>).
proc qc::lcfg {key {id ""}} {
    variable cfg
    if {$id eq ""} {set id $::qc::lang}
    return [expr {[info exists cfg($key.$id)] ? $cfg($key.$id) : ""}]
}

proc qc::loadCfg {} {
    variable cfg
    set rc [file join [homeDir] .qconsolerc]
    if {[file readable $rc]} {
        catch {
            dict for {k v} [readFile $rc] {set cfg($k) $v}
        }
    }
    if {![string is integer -strict $cfg(fontsize)]} {set cfg(fontsize) 11}
}

proc qc::saveCfg {} {
    variable cfg
    catch {
        set cfg(geometry) [wm geometry .]
    }
    catch {
        if {".side" in [.hp panes]} {set cfg(sidew) [.hp sashpos 0]}
        if {".md" in [.hp panes]} {set cfg(mdw) [winfo width .md]}
        if {[winfo exists .mdw] && [wm state .mdw] ne "withdrawn"} {
            set cfg(mdgeom) [wm geometry .mdw]
        }
    }
    set out ""
    foreach k [lsort [array names cfg]] {append out [list $k $cfg($k)] \n}
    catch {writeFile [file join [homeDir] .qconsolerc] $out}
}

# ---------------------------------------------------------------------------
# Tema
# ---------------------------------------------------------------------------

# Cor entre fg e bg, com fg na proporção a (0..1).
proc qc::blend {fg bg a} {
    lassign [winfo rgb . $fg] r1 g1 b1
    lassign [winfo rgb . $bg] r2 g2 b2
    format #%02x%02x%02x {*}[lmap c1 [list $r1 $g1 $b1] c2 [list $r2 $g2 $b2] {
        expr {round(($c1 * $a + $c2 * (1 - $a)) / 257.0)}}]
}

# Imagem w x h de um retângulo com pontas arredondadas (raio = metade do lado
# menor), já misturado ao fundo bg; a borda é suavizada por supersampling 4x4.
proc qc::roundImg {w h fg bg} {
    set img [image create photo -width $w -height $h]
    # poucas coberturas distintas: cada cor é calculada uma vez só
    set rows [lmap row [roundMask $w $h] {
        lmap n $row {
            if {![info exists col($n)]} {set col($n) [blend $fg $bg [expr {$n / 16.0}]]}
            set col($n)
        }
    }]
    $img put $rows
    return $img
}

# Cobertura (0 a 16 subpixels) de cada pixel da pílula w x h; depende só do
# tamanho, então fica guardada.
proc qc::roundMask {w h} {
    variable roundMasks
    if {[info exists roundMasks($w,$h)]} {return $roundMasks($w,$h)}
    set r [expr {min($w, $h) / 2.0}]
    set rows {}
    for {set y 0} {$y < $h} {incr y} {
        set row {}
        for {set x 0} {$x < $w} {incr x} {
            set n 0
            foreach sy {0.125 0.375 0.625 0.875} {
                foreach sx {0.125 0.375 0.625 0.875} {
                    set px [expr {$x + $sx}]
                    set py [expr {$y + $sy}]
                    set cx [expr {max($r, min($w - $r, $px))}]
                    set cy [expr {max($r, min($h - $r, $py))}]
                    if {hypot($px - $cx, $py - $cy) <= $r} {incr n}
                }
            }
            lappend row $n
        }
        lappend rows $row
    }
    return [set roundMasks($w,$h) $rows]
}

# Barra de rolagem fina, sem setas, com polegar arredondado sobre o fundo bg.
# prefix "" redefine o estilo padrão; "Con." cria Con.Vertical.TScrollbar etc.
proc qc::scrollStyle {prefix bg} {
    variable C
    set e Qc$prefix
    set tr [image create photo -width 10 -height 10]
    $tr put $bg -to 0 0 10 10
    foreach o {Vertical Horizontal} {
        if {$o eq "Vertical"} {
            set wh {6 16}; set b {3 6 3 6}; set st ns; set dim -width
        } else {
            set wh {16 6}; set b {6 3 6 3}; set st we; set dim -height
        }
        set n [roundImg {*}$wh $C(thumb) $bg]
        set a [roundImg {*}$wh $C(thumbact) $bg]
        ttk::style element create $e.$o.Scrollbar.trough image $tr -border 0 $dim 10
        ttk::style element create $e.$o.Scrollbar.thumb image \
            [list $n active $a pressed $a] -border $b -sticky $st
        ttk::style layout $prefix$o.TScrollbar [list $e.$o.Scrollbar.trough \
            -sticky $st -children [list $e.$o.Scrollbar.thumb -expand 1]]
    }
}

proc qc::setupTheme {} {
    variable C
    variable cfg
    set fam [pickFont]
    font create QcMono -family $fam -size $cfg(fontsize)
    font create QcMonoB -family $fam -size $cfg(fontsize) -weight bold
    font create QcMonoI -family $fam -size $cfg(fontsize) -slant italic
    font create QcMonoBI -family $fam -size $cfg(fontsize) -weight bold -slant italic

    tk_setPalette background $C(ui) foreground $C(uifg) \
        activeBackground $C(accent) activeForeground #ffffff \
        selectBackground $C(sel) selectForeground #ffffff \
        highlightColor $C(accent) highlightBackground $C(ui) \
        insertBackground $C(caret) disabledForeground #6d6d6d \
        troughColor $C(trough) selectColor $C(field)
    option add *Menu.relief flat
    option add *Menu.activeBorderWidth 0
    option add *Menu.borderWidth 1
    # marca das opções de menu (o selectColor da paleta some no fundo)
    option add *Menu.selectColor $C(uifg)
    option add *TCombobox*Listbox.background $C(field)
    option add *TCombobox*Listbox.foreground $C(edfg)

    ttk::style theme use clam
    ttk::style configure . -background $C(ui) -foreground $C(uifg) \
        -fieldbackground $C(field) -bordercolor $C(border) \
        -lightcolor $C(ui) -darkcolor $C(ui) -troughcolor $C(trough) \
        -selectbackground $C(sel) -selectforeground #ffffff \
        -insertcolor $C(caret) -arrowcolor $C(uifg) -focuscolor $C(accent)
    ttk::style map . -background [list disabled $C(ui) active $C(uiactive)] \
        -foreground [list disabled #6d6d6d]
    ttk::style configure TButton -padding {8 3} -background $C(uiactive) \
        -bordercolor #555555 -lightcolor $C(uiactive) -darkcolor $C(uiactive)
    ttk::style map TButton -background [list disabled $C(ui) pressed $C(accent) active #56595c]
    ttk::style configure Tool.TButton -padding {8 3} -width 0 -background $C(ui) \
        -bordercolor $C(ui) -lightcolor $C(ui) -darkcolor $C(ui) -relief flat
    ttk::style map Tool.TButton -background [list disabled $C(ui) pressed $C(accent) active $C(uiactive)] \
        -bordercolor [list active #5e6164]
    # seletor Texto | Dividido | Visualização (Markdown)
    ttk::style configure Mode.Toolbutton -padding {7 2} -background $C(ui) \
        -bordercolor $C(ui) -lightcolor $C(ui) -darkcolor $C(ui) -relief flat
    ttk::style map Mode.Toolbutton \
        -background [list selected $C(accent) active $C(uiactive)] \
        -foreground [list selected #ffffff]
    ttk::style configure TEntry -fieldbackground $C(field) -foreground $C(edfg) \
        -bordercolor #555555 -lightcolor $C(field) -darkcolor $C(field) -padding 3
    ttk::style map TEntry -bordercolor [list focus $C(accent)]
    ttk::style configure TCombobox -fieldbackground $C(field) -foreground $C(edfg) \
        -bordercolor #555555 -lightcolor $C(field) -darkcolor $C(field) \
        -background $C(uiactive) -arrowcolor $C(uifg) -padding 2
    ttk::style map TCombobox -fieldbackground [list readonly $C(field)] \
        -foreground [list readonly $C(edfg)] -selectbackground [list readonly $C(field)] \
        -selectforeground [list readonly $C(edfg)]
    ttk::style configure NotFound.TEntry -fieldbackground #5a2a2a
    ttk::style configure TCheckbutton -indicatorbackground $C(field) \
        -indicatorforeground $C(uifg)
    ttk::style map TCheckbutton -indicatorbackground [list selected $C(accent)] \
        -background [list active $C(ui)]
    scrollStyle "" $C(edbg)
    scrollStyle Con. $C(conbg)
    ttk::style configure Sash -sashthickness 6 -gripcount 0 -background $C(ui)
    ttk::style configure Status.TLabel -padding {6 2} -foreground #9a9a9a
    ttk::style configure Head.TLabel -padding {6 2} -foreground #8a8a8a \
        -background $C(trough)
    ttk::style configure Head.TFrame -background $C(trough)
    ttk::style configure Head.TButton -padding {4 0} -width 0 -background $C(trough) \
        -bordercolor $C(trough) -lightcolor $C(trough) -darkcolor $C(trough) -relief flat
    ttk::style map Head.TButton -background [list pressed $C(accent) active $C(uiactive)]
    ttk::style configure Treeview -background $C(gutbg) -fieldbackground $C(gutbg) \
        -foreground $C(edfg) -bordercolor $C(gutbg) -lightcolor $C(gutbg) \
        -darkcolor $C(gutbg) -indent 14 \
        -rowheight [expr {[font metrics TkDefaultFont -linespace] + 5}]
    ttk::style map Treeview -background [list selected $C(sel)] \
        -foreground [list selected #ffffff]
}

# Temas escuros. Cada um dá poucas cores base (bg editor, ui painéis, fg
# texto, accent botões/seleção, caret) e as de sintaxe; o resto (gutter,
# linha atual, guias, rolagem, saída, prévia do Markdown) é derivado.
# "darcula" é a paleta original acima, sem mudanças. x: cores para tags que
# as linguagens definem por conta própria (HTML, CSS, JSON, YAML, Markdown).
namespace eval qc {
    variable themeX {}
    variable themes {
        darcula {name "Darcula (original)"}
        neon {
            name "Neon"
            base {bg #1b1726 ui #15121f fg #f4eeff accent #b0307a caret #36f9f6}
            S {
                keyword {#ff4fa3 B} defname {#fede5d B} type {#36f9f6 {}}
                string {#72f1b8 {}} comment {#8a84b0 I} number {#f97e72 {}}
                var {#ff9e64 {}} interp {#ff9e64 {}} option {#c792ea {}}
                annot {#c792ea {}} brace {#fede5d {}} directive {#c792ea I}
                builtin {#36f9f6 {}} constant {#f97e72 B} symbol {#c792ea {}}
                todo {#fede5d BI}
            }
            rainbow {#fede5d #ff4fa3 #36f9f6 #72f1b8 #f97e72 #c792ea}
            x {key #36f9f6 tag #ff4fa3 attr #fede5d prop #36f9f6 mdhead #ff4fa3
               mdmark #ff4fa3 mdcode #72f1b8 mdlink #36f9f6 mdhtml #ff4fa3 mdem #c792ea}
        }
        vampiro {
            name "Vampiro"
            base {bg #22212c ui #1b1a23 fg #f8f8f2 accent #6c4fb8 caret #ff79c6}
            S {
                keyword {#ff79c6 B} defname {#50fa7b B} type {#8be9fd I}
                string {#f1fa8c {}} comment {#7970a9 I} number {#bd93f9 {}}
                var {#ffb86c {}} interp {#ffb86c {}} option {#ffb86c {}}
                annot {#50fa7b {}} brace {#ff79c6 {}} directive {#ff79c6 I}
                builtin {#8be9fd {}} constant {#bd93f9 B} symbol {#ffb86c {}}
                todo {#ffb86c BI}
            }
            rainbow {#f1fa8c #ff79c6 #8be9fd #50fa7b #ffb86c #bd93f9}
            x {key #8be9fd tag #ff79c6 attr #50fa7b prop #8be9fd mdhead #bd93f9
               mdmark #ff79c6 mdcode #f1fa8c mdlink #8be9fd mdhtml #ff79c6 mdem #ffb86c}
        }
        brasa {
            name "Brasa"
            base {bg #1f201b ui #191a16 fg #f8f8f2 accent #a8295c caret #f8f8f0}
            S {
                keyword {#f92672 B} defname {#a6e22e B} type {#66d9ef I}
                string {#e6db74 {}} comment {#88846f I} number {#ae81ff {}}
                var {#fd971f {}} interp {#fd971f {}} option {#fd971f {}}
                annot {#a6e22e {}} brace {#e6db74 {}} directive {#f92672 I}
                builtin {#66d9ef {}} constant {#ae81ff B} symbol {#ae81ff {}}
                todo {#fd971f BI}
            }
            rainbow {#e6db74 #f92672 #66d9ef #a6e22e #fd971f #ae81ff}
            x {key #66d9ef tag #f92672 attr #a6e22e prop #66d9ef mdhead #f92672
               mdmark #f92672 mdcode #e6db74 mdlink #66d9ef mdhtml #f92672 mdem #fd971f}
        }
        meianoite {
            name "Meia-noite"
            base {bg #1a1b26 ui #16161e fg #c0caf5 accent #3d59a1 caret #7aa2f7}
            S {
                keyword {#bb9af7 B} defname {#7aa2f7 B} type {#2ac3de {}}
                string {#9ece6a {}} comment {#5f6996 I} number {#ff9e64 {}}
                var {#f7768e {}} interp {#7dcfff {}} option {#e0af68 {}}
                annot {#e0af68 {}} brace {#e0af68 {}} directive {#bb9af7 I}
                builtin {#7dcfff {}} constant {#ff9e64 B} symbol {#73daca {}}
                todo {#e0af68 BI}
            }
            rainbow {#e0af68 #bb9af7 #7dcfff #9ece6a #ff9e64 #f7768e}
            x {key #7aa2f7 tag #f7768e attr #bb9af7 prop #73daca mdhead #7aa2f7
               mdmark #bb9af7 mdcode #9ece6a mdlink #7dcfff mdhtml #f7768e mdem #e0af68}
        }
        oceano {
            name "Oceano"
            base {bg #0f111a ui #0b0d14 fg #eeffff accent #2f5f9e caret #ffcc00}
            S {
                keyword {#c792ea B} defname {#82aaff B} type {#ffcb6b {}}
                string {#c3e88d {}} comment {#546e7a I} number {#f78c6c {}}
                var {#f07178 {}} interp {#89ddff {}} option {#89ddff {}}
                annot {#ffcb6b {}} brace {#89ddff {}} directive {#c792ea I}
                builtin {#82aaff {}} constant {#f78c6c B} symbol {#89ddff {}}
                todo {#ffcb6b BI}
            }
            rainbow {#ffcb6b #c792ea #89ddff #c3e88d #f78c6c #f07178}
            x {key #82aaff tag #f07178 attr #c792ea prop #89ddff mdhead #82aaff
               mdmark #c792ea mdcode #c3e88d mdlink #89ddff mdhtml #f07178 mdem #ffcb6b}
        }
        carbono {
            name "Carbono (alto contraste)"
            base {bg #0d0d0d ui #141414 fg #ffffff accent #1f5fc4 caret #00e5ff}
            S {
                keyword {#ff5f87 B} defname {#ffd700 B} type {#00d7ff {}}
                string {#87ff5f {}} comment {#7a7a7a I} number {#ffaf00 {}}
                var {#d787ff {}} interp {#d787ff {}} option {#5fd7af {}}
                annot {#5fd7af {}} brace {#ffd700 {}} directive {#ff5f87 I}
                builtin {#00d7ff {}} constant {#ffaf00 B} symbol {#d787ff {}}
                todo {#ffd700 BI}
            }
            rainbow {#ffd700 #ff5f87 #00d7ff #87ff5f #ffaf00 #d787ff}
            x {key #00d7ff tag #ff5f87 attr #ffd700 prop #00d7ff mdhead #ff5f87
               mdmark #ff5f87 mdcode #87ff5f mdlink #00d7ff mdhtml #ff5f87 mdem #d787ff}
        }
    }
}

# Troca as cores de C, S e rainbow pelas do tema id (antes de setupTheme).
proc qc::applyTheme {id} {
    variable themes
    variable C
    variable S
    variable rainbow
    variable themeX
    if {![dict exists $themes $id] || ![dict exists $themes $id base]} {return}
    set th [dict get $themes $id]
    dict with th base {}
    set S [dict merge $S [dict get $th S]]
    set rainbow [dict get $th rainbow]
    set themeX {}
    dict for {t c} [dict get $th x] {dict set themeX $t [list $c {}]}
    dict set themeX mdhead [list [dict get $th x mdhead] B]
    dict set themeX mdem [list [dict get $th x mdem] I]
    set str [lindex [dict get $S string] 0]
    set kw [lindex [dict get $S keyword] 0]
    set ty [lindex [dict get $S type] 0]
    set conbg [blend #000000 $bg 0.25]
    array set C [list \
        ui $ui uifg [blend $fg $ui 0.75] uiactive [blend $fg $ui 0.14] \
        field $bg border $bg trough [blend #000000 $ui 0.2] \
        accent $accent sel [blend $accent $bg 0.6] \
        thumb [blend $fg $bg 0.16] thumbact [blend $fg $bg 0.32] \
        edbg $bg edfg $fg caret $caret \
        gutbg $bg gutfg [blend $fg $bg 0.42] gutcur $fg \
        curline [blend $fg $bg 0.07] found [blend $str $bg 0.3] \
        bmatch [blend $ty $bg 0.28] bbad [blend #ff3b3b $bg 0.45] \
        errline [blend #ff4f4f $bg 0.2] warnline [blend #f0c040 $bg 0.16] \
        conbg $conbg confg [blend $fg $conbg 0.82] \
        ruler [blend $fg $bg 0.1] indguide [blend $fg $bg 0.07] \
        indguideact [blend $fg $bg 0.3] occ [blend $accent $bg 0.35] \
        unused [blend $fg $bg 0.38] info [blend $fg $conbg 0.45] \
        stderr [lindex [dict get $S keyword] 0] \
        result $str warn [lindex [dict get $S option] 0] \
        gitold [blend #ff4f4f $bg 0.12] \
        mdfg [blend $fg $bg 0.88] mdhead $fg mdmuted [blend $fg $bg 0.55] \
        mdlink [dict get $th x mdlink] mdcode [dict get $th x mdcode] \
        mdcodebg [blend $fg $bg 0.1] mdprebg $conbg mdrule [blend $fg $bg 0.22] \
        mdquotebg [blend $fg $bg 0.06] mdthbg [blend $fg $bg 0.1]]
}

# Exibir > Tema: as cores estão espalhadas por todos os widgets, então o
# tema novo vale ao reiniciar.
proc qc::themeChanged {} {
    saveCfg
    set r [tk_messageBox -parent . -icon question -type yesno -title Tema \
        -message "O tema novo vale ao reiniciar o editor. Reiniciar agora?"]
    if {$r eq "yes"} {quit 1}
}

# ---------------------------------------------------------------------------
# Interface
# ---------------------------------------------------------------------------

proc qc::buildUI {} {
    variable C
    variable cfg
    variable ed
    variable con
    variable gut
    variable langs

    wm title . qconsole
    wm geometry . $cfg(geometry)
    wm minsize . 500 350
    . configure -background $C(ui)

    buildMenus

    # Barra de ferramentas
    ttk::frame .tb -padding {4 3}
    set i 0
    foreach {name label cmd} {
        new   "Novo"         qc::newFile
        open  "Abrir…"       qc::openFile
        save  "Salvar"       qc::save
        -     -              -
        undo  "↶"            {qc::editCmd undo}
        redo  "↷"            {qc::editCmd redo}
        -     -              -
        run   "▶ Executar"   {qc::run 0}
        stop  "■ Parar"      qc::stop
        clear "⌫ Limpar"     qc::clearConsole
        opts  "Opções…"      qc::optionsDialog
        -     -              -
        find  "Localizar"    {qc::showFind 0}
    } {
        if {$name eq "-"} {
            ttk::separator .tb.s[incr i] -orient vertical
            pack .tb.s$i -side left -fill y -padx 4 -pady 2
            continue
        }
        ttk::button .tb.$name -text $label -style Tool.TButton -command $cmd \
            -takefocus 0
        pack .tb.$name -side left
    }
    .tb.stop state disabled
    ttk::combobox .tb.lang -state readonly -width 15 -takefocus 0 \
        -textvariable ::qc::langName
    bind .tb.lang <<ComboboxSelected>> {
        qc::setLang [lindex $::qc::langs [.tb.lang current]]
        focus $::qc::ed
    }
    pack .tb.lang -side right -padx 4
    # modo de exibição do Markdown (só aparece com aba Markdown ativa)
    ttk::frame .tb.md
    foreach {v t} {editor "Texto" split "Dividido" preview "Visualização"} {
        ttk::radiobutton .tb.md.$v -text $t -value $v -variable ::qc::mdMode \
            -style Mode.Toolbutton -takefocus 0 -command qc::mdModeSet
        pack .tb.md.$v -side left
    }

    # Painel lateral (árvore de arquivos) | painéis editor / console
    ttk::panedwindow .hp -orient horizontal
    buildSide
    buildPreview .md .pw.ed
    ttk::panedwindow .pw -orient vertical

    # editor: barra de abas em cima; cada aba é um widget text (ver newEditor)
    # na coluna 1 da linha 1, e só o da aba ativa fica visível
    set f [ttk::frame .pw.ed]
    buildTabBar $f.tabs
    set gut [canvas $f.gut -background $C(gutbg) -highlightthickness 0 -bd 0 -width 40]
    ttk::scrollbar $f.sy -orient vertical -command {qc::hostScroll .pw.ed yview}
    ttk::scrollbar $f.sx -orient horizontal -command {qc::hostScroll .pw.ed xview}
    buildFindBar $f.find
    grid $f.tabs -row 0 -column 0 -columnspan 3 -sticky ew
    grid $gut -row 1 -column 0 -sticky nsew
    grid $f.sy -row 1 -column 2 -sticky ns
    grid $f.sx -row 2 -column 1 -sticky ew
    grid $f.find -row 3 -column 0 -columnspan 3 -sticky ew
    grid columnconfigure $f 1 -weight 1
    grid rowconfigure $f 1 -weight 1
    grid remove $f.find
    if {$cfg(wrap)} {grid remove $f.sx}

    # parte de baixo: saída | terminal (lado a lado ou um no lugar do outro)
    ttk::panedwindow .pw.bot -orient horizontal
    set f [ttk::frame .pw.co]
    ttk::frame $f.head -style Head.TFrame
    ttk::label $f.head.l -text "Saída" -style Head.TLabel -anchor w
    ttk::button $f.head.t -text "Terminal" -style Head.TButton -takefocus 0 \
        -command {qc::showTerminal 1}
    pack $f.head.l -side left -fill x -expand 1
    set con [text $f.t -background $C(conbg) -foreground $C(confg) \
        -insertbackground $C(caret) -selectbackground $C(sel) \
        -selectforeground {} -inactiveselectbackground $C(sel) \
        -font QcMono -wrap char -bd 0 -highlightthickness 0 -padx 6 -pady 4 \
        -state disabled -cursor xterm -yscrollcommand [list $f.sy set]]
    ttk::scrollbar $f.sy -orient vertical -style Con.Vertical.TScrollbar \
        -command [list $con yview]
    grid $f.head - -sticky ew
    grid $con $f.sy -sticky nsew
    grid columnconfigure $f 0 -weight 1
    grid rowconfigure $f 1 -weight 1

    buildTerminal

    .pw add .pw.ed -weight 3
    .pw add .pw.bot -weight 1
    .pw.bot add .pw.co -weight 1
    .hp add .pw -weight 1

    # Barra de status
    ttk::frame .sb
    # -width 1: mensagens longas não podem alargar a janela (evita loop com as abas)
    ttk::label .sb.msg -textvariable ::qc::status -style Status.TLabel -anchor w -width 1
    ttk::label .sb.pos -textvariable ::qc::lncol -style Status.TLabel
    ttk::label .sb.run -textvariable ::qc::interp -style Status.TLabel
    pack .sb.run .sb.pos -side right
    pack .sb.msg -side left -fill x -expand 1

    pack .tb -side top -fill x
    pack .sb -side bottom -fill x
    pack .hp -side top -fill both -expand 1

    setupTags
    setupBindings
    activateTab [newEditor]

    bind $gut <Configure> qc::schedGutter
    wm protocol . WM_DELETE_WINDOW qc::quit

    # divisor em 70% editor / 30% console até o usuário arrastá-lo
    bind .pw <Configure> qc::initSash
    bind .pw <ButtonPress-1> {+bind .pw <Configure> {}}
}

proc qc::initSash {} {
    set h [winfo height .pw]
    if {$h > 50} {catch {.pw sashpos 0 [expr {int($h * 0.70)}]}}
}

proc qc::buildMenus {} {
    variable cfg
    variable langs
    menu .mb -tearoff 0
    . configure -menu .mb

    set m [menu .mb.file -tearoff 0]
    .mb add cascade -label Arquivo -underline 0 -menu $m
    $m add command -label "Novo" -accelerator Ctrl+N -command qc::newFile
    $m add cascade -label "Novo a partir de modelo" -menu [menu $m.tpl -tearoff 0]
    $m add command -label "Abrir…" -accelerator Ctrl+O -command qc::openFile
    $m add cascade -label "Arquivos recentes" -menu [menu $m.recent -tearoff 0]
    $m add command -label "Abrir pasta…" -accelerator Ctrl+Shift+O -command qc::openFolder
    $m add cascade -label "Pastas recentes" -menu [menu $m.recentdirs -tearoff 0]
    $m add command -label "Fechar pasta" -command qc::closeFolder
    $m add separator
    $m add command -label "Salvar" -accelerator Ctrl+S -command qc::save
    $m add command -label "Salvar como…" -accelerator Ctrl+Shift+S -command qc::saveAs
    $m add command -label "Salvar todos" -accelerator Ctrl+Alt+S -command qc::saveAll
    $m add command -label "Exportar para HTML…" -accelerator Ctrl+Shift+E -command qc::mdExport
    $m add command -label "Abrir no navegador" -command qc::mdBrowser
    $m add command -label "Fechar aba" -accelerator Ctrl+F4 -command qc::closeFile
    $m add command -label "Próxima aba" -accelerator Ctrl+Tab -command {qc::cycleTab 1}
    $m add command -label "Aba anterior" -accelerator Ctrl+Shift+Tab -command {qc::cycleTab -1}
    $m add command -label "Desacoplar / acoplar aba" -accelerator Ctrl+Shift+T -command qc::toggleDock
    $m add command -label "Dividir à direita" -accelerator Ctrl+\\ -command {qc::splitTab horizontal}
    $m add command -label "Dividir abaixo" -accelerator Ctrl+| -command {qc::splitTab vertical}
    $m add command -label "Juntar divisão" -command {
        if {[set e [qc::splitEd]] ne ""} {qc::dock $e}
    }
    $m add separator
    $m add command -label "Sair" -accelerator Ctrl+Q -command qc::quit
    updateRecentMenu

    set m [menu .mb.edit -tearoff 0]
    .mb add cascade -label Editar -underline 0 -menu $m
    $m add command -label "Desfazer" -accelerator Ctrl+Z -command {qc::editCmd undo}
    $m add command -label "Refazer" -accelerator Ctrl+Y -command {qc::editCmd redo}
    $m add separator
    $m add command -label "Recortar" -accelerator Ctrl+X -command {event generate $::qc::ed <<Cut>>}
    $m add command -label "Copiar" -accelerator Ctrl+C -command {event generate [focus] <<Copy>>}
    $m add command -label "Colar" -accelerator Ctrl+V -command {qc::paste $::qc::ed}
    $m add command -label "Selecionar tudo" -accelerator Ctrl+A -command {qc::selectAll $::qc::ed}
    $m add separator
    $m add command -label "Duplicar linha" -accelerator Ctrl+Shift+D -command qc::duplicateLine
    $m add command -label "Mover linha para cima" -accelerator Ctrl+Shift+↑ -command {qc::moveLines -1}
    $m add command -label "Mover linha para baixo" -accelerator Ctrl+Shift+↓ -command {qc::moveLines 1}
    $m add command -label "Comentar/descomentar" -accelerator Ctrl+/ -command qc::toggleComment
    $m add command -label "Maiúsculas" -accelerator Ctrl+Shift+U -command {qc::changeCase toupper}
    $m add command -label "Minúsculas" -accelerator Ctrl+U -command {qc::changeCase tolower}
    $m add command -label "Formatar código" -accelerator Ctrl+Shift+F -command qc::formatCode
    $m add checkbutton -label "Formatar ao salvar"
    $m add command -label "Verificar código (linter)" -accelerator F8 -command qc::lint
    $m add checkbutton -label "Verificar ao salvar"
    $m add separator
    $m add command -label "Completar palavra" -accelerator Ctrl+Espaço -command {focus $::qc::ed; qc::acShow 1}
    $m add checkbutton -label "Formatar o bloco ao fechar \}" -variable ::qc::cfg(closefmt)
    $m add checkbutton -label "Sugerir ao digitar" -variable ::qc::cfg(autocomp)
    $m add command -label "Importar nome no cursor" -accelerator Alt+Enter -command qc::importAtCursor
    $m add separator
    $m add command -label "Selecionar próxima ocorrência" -accelerator Ctrl+D -command {focus $::qc::ed; qc::selectNext}
    $m add command -label "Selecionar todas as ocorrências" -accelerator Alt+F3 \
        -command {focus $::qc::ed; qc::selectAllOcc}
    $m add separator
    $m add command -label "Localizar…" -accelerator Ctrl+F -command {qc::showFind 0}
    $m add command -label "Substituir…" -accelerator Ctrl+H -command {qc::showFind 1}
    $m add command -label "Procurar em arquivos…" -accelerator Ctrl+Shift+P -command qc::findInFiles
    $m add command -label "Localizar próximo" -accelerator F3 -command {qc::findNext 1}
    $m add command -label "Localizar anterior" -accelerator Shift+F3 -command {qc::findNext 0}
    $m add command -label "Ir para arquivo…" -accelerator Ctrl+P -command qc::quickOpen
    $m add command -label "Ir para símbolo…" -accelerator Ctrl+Alt+N -command {qc::quickOpen @}
    $m add command -label "Ir para linha…" -accelerator Ctrl+G -command qc::gotoDialog
    $m add command -label "Ir para definição" -accelerator F12 -command qc::goToDefinition
    $m add command -label "Membros do tipo…" -accelerator Ctrl+F12 -command qc::typeMembers
    $m add command -label "Voltar" -accelerator Alt+← -command qc::navBack
    $m add command -label "Listar TODOs…" -accelerator Ctrl+Shift+L -command qc::todoList
    $m add command -label "Listar definições não usadas…" -command qc::unusedList
    $m add separator
    $m add command -label "Renomear símbolo…" -accelerator Shift+F6 -command qc::renameSymbol
    $m add command -label "Desfazer em arquivos" -state disabled -command qc::rnUndoLast

    set m [menu .mb.lang -tearoff 0]
    .mb add cascade -label Linguagem -underline 0 -menu $m
    foreach id $langs {
        $m add radiobutton -label [lget name $id] -value $id -variable ::qc::langSel \
            -command [list qc::setLang $id]
    }
    if {[info commands ::qc::lang::scheme::writeHeader] ne ""} {
        $m add separator
        $m add command -label "Indicar implementação de Scheme no arquivo" \
            -command ::qc::lang::scheme::writeHeader
    }
    if {[info commands ::qc::gradle::reloadCurrent] ne ""} {
        $m add separator
        $m add command -label "Recarregar classpath (Gradle, Kawa)" -command ::qc::gradle::reloadCurrent
    }
    if {[info commands ::qc::lang::go::diagnose] ne ""} {
        $m add separator
        $m add command -label "Diagnóstico do Go (imports e F12 no cursor)" \
            -command ::qc::lang::go::diagnose
    }

    set m [menu .mb.script -tearoff 0]
    .mb add cascade -label Executar -underline 1 -menu $m
    $m add command -label "Executar" -accelerator Ctrl+R -command {qc::run 0}
    $m add command -label "Executar seleção" -accelerator Ctrl+Shift+R -command {qc::run 1}
    $m add command -label "Interromper" -accelerator Ctrl+Break -command qc::stop -state disabled
    $m add command -label "Executar comando do projeto" -accelerator Ctrl+Alt+R -command qc::runMain
    $m add cascade -label "Comandos do projeto" -menu [menu $m.proj -tearoff 0 \
        -postcommand qc::updateProjMenu]
    $m add command -label "Editar comandos do projeto (.qconsole)" -command qc::editProjectFile
    $m add separator
    $m add command -label "Limpar saída" -accelerator Ctrl+W -command qc::clearConsole
    $m add checkbutton -label "Limpar saída antes de executar" -variable ::qc::cfg(autoclear)
    $m add checkbutton -label "Salvar todos ao executar" -variable ::qc::cfg(saverun)
    $m add separator
    $m add command -label "Opções de execução…" -accelerator Ctrl+E -command qc::optionsDialog

    set m [menu .mb.view -tearoff 0]
    .mb add cascade -label Exibir -underline 2 -menu $m
    $m add command -label "Aumentar fonte" -accelerator Ctrl++ -command {qc::zoom 1}
    $m add command -label "Diminuir fonte" -accelerator Ctrl+- -command {qc::zoom -1}
    $m add command -label "Fonte padrão" -accelerator Ctrl+0 -command {qc::zoom 0}
    $m add cascade -label "Tema" -menu [menu $m.theme -tearoff 0]
    foreach {id def} $::qc::themes {
        $m.theme add radiobutton -label [dict get $def name] -value $id \
            -variable ::qc::cfg(theme) -command qc::themeChanged
    }
    $m add separator
    $m add checkbutton -label "Quebra de linha" -variable ::qc::cfg(wrap) -command qc::applyWrap
    $m add checkbutton -label "Guias de coluna" -variable ::qc::cfg(rulerson) -command qc::applyRulers
    $m add command -label "Colunas das guias…" -command qc::rulersDialog
    $m add checkbutton -label "Guias de indentação" -variable ::qc::cfg(indentguides) \
        -command qc::applyRulers
    $m add separator
    $m add command -label "Recolher bloco" -accelerator Ctrl+Shift+\[ -command qc::foldCursor
    $m add command -label "Expandir bloco" -accelerator Ctrl+Shift+\] -command qc::unfoldCursor
    $m add command -label "Recolher tudo" -command qc::foldAll
    $m add command -label "Expandir tudo" -command qc::unfoldAll
    $m add separator
    $m add checkbutton -label "Mostrar definição ao passar o mouse" -variable ::qc::cfg(hoverdef) \
        -command qc::tipHide
    $m add checkbutton -label "Apagar definições não usadas" -variable ::qc::cfg(unused) \
        -command {qc::unusedSched 0}
    $m add checkbutton -label "Marcar alterações do git" -variable ::qc::cfg(gitmarks) \
        -command qc::gitToggle
    $m add checkbutton -label "Símbolos no lugar de palavras (define, lambda → λ)" \
        -variable ::qc::cfg(pretty) -command qc::highlight
    $m add checkbutton -label "Painel de arquivos" -accelerator Ctrl+B \
        -variable ::qc::cfg(sidebar) -command qc::applySide
    $m add checkbutton -label "Arquivos ocultos (.*) no painel" \
        -variable ::qc::cfg(treehidden) -command qc::refreshFolder
    $m add command -label "Esconder no painel…" -command qc::treeHideDialog
    $m add checkbutton -label "Pré-visualização do Markdown" -accelerator Ctrl+Shift+M \
        -variable ::qc::cfg(mdpreview) -command qc::mdApply
    $m add checkbutton -label "Pré-visualização em janela própria" \
        -variable ::qc::cfg(mdsep) -command {qc::mdSepSet $::qc::cfg(mdsep)}
    $m add separator
    $m add checkbutton -label "Terminal" -accelerator Ctrl+' \
        -variable ::qc::cfg(terminal) -command qc::applyTerminal
    $m add radiobutton -label "Terminal ao lado da saída" -value side \
        -variable ::qc::cfg(termpos) -command qc::applyTerminal
    $m add radiobutton -label "Terminal no lugar da saída" -value replace \
        -variable ::qc::cfg(termpos) -command qc::applyTerminal
    $m add command -label "Comando do terminal…" -command qc::termDialog

    set m [menu .mb.git -tearoff 0]
    .mb add cascade -label Git -underline 0 -menu $m
    $m add command -label "Comparar com o HEAD" -accelerator Ctrl+Alt+D -command qc::diffHead
    $m add command -label "Comparar com arquivo…" -command qc::diffWithFile
    $m add command -label "Resolver conflitos…" -accelerator Ctrl+Alt+M -command qc::mergeResolve
    $m add separator
    $m add command -label "Histórico do arquivo" -accelerator Ctrl+Alt+H -command {qc::gitHistory 0}
    $m add command -label "Histórico do repositório" -command {qc::gitHistory 1}
    $m add separator
    $m add checkbutton -label "Marcar alterações no editor" -variable ::qc::cfg(gitmarks) \
        -command qc::gitToggle

    set m [menu .mb.help -tearoff 0]
    .mb add cascade -label Ajuda -underline 1 -menu $m
    $m add command -label "Atalhos" -command qc::showShortcuts
    $m add command -label "Sobre" -command qc::about

    # menus de contexto
    set m [menu .edpop -tearoff 0]
    $m add command -label "Ir para definição" -accelerator F12 -command qc::goToDefinition
    $m add command -label "Membros do tipo…" -accelerator Ctrl+F12 -command qc::typeMembers
    $m add command -label "Renomear símbolo…" -accelerator Shift+F6 -command qc::renameSymbol
    $m add separator
    $m add command -label "Recortar" -command {event generate $::qc::ed <<Cut>>}
    $m add command -label "Copiar" -command {event generate $::qc::ed <<Copy>>}
    $m add command -label "Colar" -command {qc::paste $::qc::ed}
    $m add separator
    $m add command -label "Selecionar tudo" -command {qc::selectAll $::qc::ed}
    $m add command -label "Executar seleção" -command {qc::run 1}
    $m add separator
    $m add command -label "Formatar código" -accelerator Ctrl+Shift+F -command qc::formatCode
    $m add command -label "Verificar código (linter)" -accelerator F8 -command qc::lint

    set m [menu .conpop -tearoff 0]
    $m add command -label "Copiar" -command {event generate $::qc::con <<Copy>>}
    $m add command -label "Selecionar tudo" -command {$::qc::con tag add sel 1.0 end}
    $m add separator
    $m add command -label "Limpar saída" -command qc::clearConsole

    # letras sublinhadas nos itens (Alt+letra abre o menu da barra; com o
    # menu aberto, a letra escolhe o item); menus refeitos na hora (recentes,
    # temas…) ganham as suas ao abrir
    bind Menu <Map> {+qc::menuUnderline %W}
}

# Sublinha, em cada item sem -underline, a primeira letra ainda não usada
# no menu (preferindo o início das palavras).
proc qc::menuUnderline {m} {
    if {[catch {$m index end} last] || $last eq "none"} return
    set used {}
    for {set i 0} {$i <= $last} {incr i} {
        if {[$m type $i] in {separator tearoff}} continue
        set u [$m entrycget $i -underline]
        if {$u >= 0} {lappend used [string tolower [string index [$m entrycget $i -label] $u]]}
    }
    for {set i 0} {$i <= $last} {incr i} {
        if {[$m type $i] in {separator tearoff}} continue
        if {[$m entrycget $i -underline] >= 0} continue
        set lab [$m entrycget $i -label]
        set cands {}
        set rest {}
        for {set k 0} {$k < [string length $lab]} {incr k} {
            if {![string is alnum [string index $lab $k]]} continue
            if {$k == 0 || ![string is alnum [string index $lab $k-1]]} {
                lappend cands $k
            } else {
                lappend rest $k
            }
        }
        lappend cands {*}$rest
        foreach k $cands {
            set c [string tolower [string index $lab $k]]
            if {$c ni $used} {
                lappend used $c
                $m entryconfigure $i -underline $k
                break
            }
        }
    }
}

proc qc::updateTemplateMenu {} {
    set m .mb.file.tpl
    $m delete 0 end
    set t [lget templates]
    if {![dict size $t]} {
        $m add command -label "(nenhum para [lget name])" -state disabled
        return
    }
    foreach label [dict keys $t] {
        $m add command -label $label -command [list qc::newFromTemplate $label]
    }
}

proc qc::buildFindBar {w} {
    ttk::frame $w -padding {4 3}
    ttk::label $w.l1 -text "Localizar:"
    ttk::entry $w.pat -textvariable ::qc::find(pat) -width 28
    ttk::button $w.prev -text "▲" -width 3 -command {qc::findNext 0} -takefocus 0
    ttk::button $w.next -text "▼" -width 3 -command {qc::findNext 1} -takefocus 0
    ttk::checkbutton $w.case -text "Aa" -variable ::qc::find(case) -command qc::markAll -takefocus 0
    ttk::checkbutton $w.re -text ".*" -variable ::qc::find(regex) -command qc::markAll -takefocus 0
    ttk::label $w.l2 -text "Substituir:"
    ttk::entry $w.rep -textvariable ::qc::find(rep) -width 22
    ttk::button $w.r1 -text "Substituir" -command qc::replaceOne -takefocus 0
    ttk::button $w.ra -text "Todos" -command qc::replaceAll -takefocus 0
    ttk::button $w.x -text "✕" -width 3 -style Tool.TButton -command qc::hideFind -takefocus 0
    ttk::label $w.info -textvariable ::qc::find(info) -foreground #8a8a8a
    pack $w.l1 $w.pat $w.prev $w.next $w.case $w.re -side left -padx 2
    pack $w.l2 -side left -padx {12 2}
    pack $w.rep $w.r1 $w.ra -side left -padx 2
    pack $w.info -side left -padx 8
    pack $w.x -side right

    if {![info exists ::qc::findTrace]} {
        set ::qc::findTrace 1
        trace add variable ::qc::find(pat) write {apply {args {after idle qc::markAll}}}
    }
    foreach e [list $w.pat $w.rep] {
        bindtags $e [list $e QcKeys TEntry [winfo toplevel $e] all]
        bind $e <Return> {qc::findNext 1; break}
        bind $e <Shift-Return> {qc::findNext 0; break}
        bind $e <Escape> {qc::hideFind; break}
    }
}

# Tags fixas de um editor (as de sintaxe vêm da linguagem).
proc qc::setupEdTags {ed} {
    variable C
    $ed tag configure curline -background $C(curline)
    $ed tag configure errline -background $C(errline)
    $ed tag configure warnline -background $C(warnline)
    $ed tag configure found -background $C(found)
    $ed tag configure bmatch -background $C(bmatch) -font QcMonoB
    $ed tag configure bbad -background $C(bbad)
    $ed tag configure msel -background $C(sel)
    $ed tag configure occ -background $C(occ)
    $ed tag configure deflink -underline 1
    $ed tag configure unused -foreground $C(unused)
    $ed tag configure pel -elide 1
    $ed tag lower curline
}

# Tags do console.
proc qc::setupTags {} {
    variable con
    variable C
    $con tag configure stdout -foreground $C(confg)
    $con tag configure stderr -foreground $C(stderr)
    $con tag configure warn -foreground $C(warn)
    $con tag configure result -foreground $C(result)
    $con tag configure info -foreground $C(info) -font QcMonoI
    $con tag configure link -underline 1
    $con tag bind link <Enter> [list $con configure -cursor hand2]
    $con tag bind link <Leave> [list $con configure -cursor xterm]
    # cores ANSI na saída do programa
    foreach {n c} {
        30 #7f7f7f 31 #ff6b68 32 #8fbf6a 33 #d7ba7d 34 #6897bb 35 #b294bb 36 #5fb3b3 37 #d0d0d0
        90 #9a9a9a 91 #ff8b88 92 #a8d88a 93 #f0d58d 94 #8ab4e0 95 #cfa8d8 96 #7fd3d3 97 #ffffff
    } {
        $con tag configure ansi$n -foreground $c
    }
    $con tag configure ansiB -font QcMonoB
    $con tag raise sel
}

proc qc::updateTabs {} {
    $::qc::ed configure -tabs [expr {[lget indent] * [font measure QcMono 0]}]
}

# Atalhos globais: a tag QcKeys fica antes da classe dos widgets para que
# atalhos como Ctrl+O/Ctrl+F não executem as ações "emacs" do Text/Entry.
proc qc::setupBindings {} {
    variable ed
    variable con
    variable globalKeys
    set keys {
        <Control-T>         qc::toggleDock
        <Control-n>         qc::newFile
        <Control-o>         qc::openFile
        <Control-s>         qc::save
        <Control-S>         qc::saveAs
        <Control-Alt-s>     qc::saveAll
        <Control-F4>        qc::closeFile
        <Control-Tab>       {qc::cycleTab 1}
        <Control-Shift-Tab> {qc::cycleTab -1}
        <Control-ISO_Left_Tab> {qc::cycleTab -1}
        <Control-Next>      {qc::cycleTab 1}
        <Control-Prior>     {qc::cycleTab -1}
        <Control-q>         qc::quit
        <Control-r>         {qc::run 0}
        <Control-Return>    {qc::run 0}
        <Control-Alt-r>     qc::runMain
        <Control-Alt-d>     qc::diffHead
        <Control-Alt-m>     qc::mergeResolve
        <Control-Alt-h>     {qc::gitHistory 0}
        <Control-R>         {qc::run 1}
        <Control-O>         qc::openFolder
        <Control-b>         qc::toggleSide
        <Control-M>         qc::mdToggle
        <Control-backslash> {qc::splitTab horizontal}
        <Control-bar>       {qc::splitTab vertical}
        <Control-E>         qc::mdExport
        <Control-apostrophe> qc::toggleTerminal
        <Control-grave>     qc::toggleTerminal
        <Control-Break>     qc::stop
        <Control-Pause>     qc::stop
        <Control-w>         qc::clearConsole
        <Control-e>         qc::optionsDialog
        <Control-f>         {qc::showFind 0}
        <Control-h>         {qc::showFind 1}
        <F3>                {qc::findNext 1}
        <Shift-F3>          {qc::findNext 0}
        <Alt-F3>            {focus $::qc::ed; qc::selectAllOcc}
        <Control-g>         qc::gotoDialog
        <Control-l>         qc::gotoDialog
        <Control-L>         qc::todoList
        <Control-F>         qc::formatCode
        <Control-braceleft> qc::foldCursor
        <Control-braceright> qc::unfoldCursor
        <F8>                qc::lint
        <F12>               qc::goToDefinition
        <Alt-Return>        qc::importAtCursor
        <Alt-KP_Enter>      qc::importAtCursor
        <Control-F12>       qc::typeMembers
        <Shift-F6>          qc::renameSymbol
        <Control-p>         qc::quickOpen
        <Control-N>         qc::quickOpen
        <Control-Alt-n>     {qc::quickOpen @}
        <Control-P>         qc::findInFiles
        <Control-Alt-f>     qc::findInFiles
        <Alt-Left>          qc::navBack
        <Control-plus>      {qc::zoom 1}
        <Control-equal>     {qc::zoom 1}
        <Control-KP_Add>    {qc::zoom 1}
        <Control-minus>     {qc::zoom -1}
        <Control-KP_Subtract> {qc::zoom -1}
        <Control-0>         {qc::zoom 0}
        <Control-a>         {qc::selectAll %W}
    }
    set globalKeys $keys
    foreach {seq cmd} $keys {
        catch {bind QcKeys $seq "$cmd; break"}
        catch {bind . $seq $cmd}
    }
    event add <<Redo>> <Control-y>

    # teclas específicas do editor
    bind QcEdit <Tab> {qc::indent 1; break}
    bind QcEdit <Shift-Tab> {qc::indent 0; break}
    catch {bind QcEdit <ISO_Left_Tab> {qc::indent 0; break}}
    bind QcEdit <Return> {qc::newline; break}
    bind QcEdit <KP_Enter> {qc::newline; break}
    bind QcEdit <KeyPress> {if {[qc::keyChar %A %s]} break}
    bind QcEdit <BackSpace> {qc::backspace; break}
    # com seleção, ←/→ vão para o início/fim dela
    bind QcEdit <Left> {if {[qc::selJump Left %s]} break}
    bind QcEdit <Right> {if {[qc::selJump Right %s]} break}
    # Ctrl+→ para no fim da última palavra da linha (ver qc::nextWordPos)
    bind QcEdit <Control-Right> {tk::TextSetCursor %W [qc::nextWordPos %W insert]; break}
    bind QcEdit <Control-Shift-Right> {tk::TextKeySelect %W [qc::nextWordPos %W insert 1]; break}
    # Home vai ao primeiro caractere não branco (Shift+Home seleciona até ele)
    bind QcEdit <Home> {qc::moveCaret Home 0; %W see insert; break}
    bind QcEdit <Shift-Home> {qc::moveCaret Home 1; %W see insert; break}
    bind QcEdit <Control-d> {qc::selectNext; break}
    bind QcEdit <Control-D> {qc::duplicateLine; break}
    bind QcEdit <Control-Shift-Up> {qc::moveLines -1; break}
    bind QcEdit <Control-Shift-Down> {qc::moveLines 1; break}
    bind QcEdit <Shift-Alt-Up> {qc::addCaretLine -1; break}
    bind QcEdit <Shift-Alt-Down> {qc::addCaretLine 1; break}
    bind QcEdit <Control-slash> {qc::toggleComment; break}
    bind QcEdit <Control-U> {qc::changeCase toupper; break}
    bind QcEdit <Control-u> {qc::changeCase tolower; break}
    bind QcEdit <<Paste>> {qc::paste %W; break}
    bind QcEdit <Control-MouseWheel> {qc::zoom [expr {%D > 0 ? 1 : -1}]; break}
    bind QcEdit <Button-3> {qc::edPopup %W %x %y %X %Y; break}
    # arrasto com o mouse: a âncora da seleção é do Tk (ver qc::syncAnchor)
    bind QcEdit <ButtonPress-1> {set ::qc::btnDown 1}
    bind QcEdit <ButtonRelease-1> {set ::qc::btnDown 0; qc::onCursor}
    bind QcEdit <<Selection>> {if {"%W" eq $::qc::ed} qc::onCursor}
    bind QcEdit <<Undo>> {qc::editCmd undo; break}
    bind QcEdit <<Redo>> {qc::editCmd redo; break}

    # QcMulti vem antes de tudo: com vários cursores ativos, aplica a tecla
    # em cada um deles
    # QcComp vem antes de tudo: com o popup de sugestões aberto, as setas,
    # Enter, Tab e Esc são dele
    bind QcComp <KeyPress> {qc::acKey %K %A %s}
    bind QcComp <Control-space> {qc::acShow 1; break}
    bind QcComp <Button> {qc::acHide}
    bind QcComp <MouseWheel> {qc::acHide}
    bind QcComp <FocusOut> {qc::acHide}
    bind QcComp <Configure> {qc::acHide}

    # dica com a definição da palavra sob o mouse
    bind QcHover <Motion> {qc::hoverSched %W %x %y %s}
    bind QcHover <Leave> {qc::tipHide; qc::linkClear}
    bind QcHover <FocusOut> qc::linkClear
    # Ctrl sobre um nome com definição: sublinhado (Ctrl+clique vai até ela)
    foreach k {Control_L Control_R} {
        bind QcHover <KeyPress-$k> {qc::tipHide; qc::linkAtPointer %W}
        bind QcHover <KeyRelease-$k> qc::linkClear
    }
    bind QcHover <KeyPress> {qc::tipHide; set ::qc::btnDown 0}
    bind QcHover <Button> qc::tipHide
    bind QcHover <MouseWheel> qc::tipHide

    bind QcMulti <KeyPress> {qc::multiKey %K %A %s}
    bind QcMulti <Button-1> {qc::multiClear}
    bind QcMulti <Button-2> {qc::multiClear}
    # Ctrl+clique num nome com definição vai até ela; fora disso (ou com
    # Alt+clique) adiciona um cursor
    bind QcMulti <Control-Button-1> {qc::ctrlClick %W %x %y; break}
    bind QcMulti <Alt-Button-1> {qc::addCaretAt %x %y; break}
    bind QcMulti <<Paste>> {if {[llength $::qc::mcur]} {qc::paste $::qc::ed; break}}
    bind QcMulti <<Cut>> {if {[llength $::qc::mcur]} {qc::multiCopy 1; break}}
    bind QcMulti <<Copy>> {if {[llength $::qc::mcur]} {qc::multiCopy 0; break}}

    bindtags $con [list $con QcKeys Text . all]
    bind $con <Button-3> {tk_popup .conpop %X %Y}
    bind $con <1> {focus %W}

    bindGutter $::qc::gut
}

# Números de linha: rolam/clicam o editor exibido naquela janela.
proc qc::bindGutter {g} {
    bind $g <MouseWheel> {[qc::hostEd [winfo parent %W]] yview scroll [expr {%D > 0 ? -3 : 3}] units}
    catch {bind $g <Button-4> {[qc::hostEd [winfo parent %W]] yview scroll -3 units}}
    catch {bind $g <Button-5> {[qc::hostEd [winfo parent %W]] yview scroll 3 units}}
    bind $g <1> {qc::activateTab [qc::hostEd [winfo parent %W]]; qc::gutterClick %x %y}
    bind $g <Enter> {qc::gutHover %W 1}
    bind $g <Leave> {qc::gutHover %W 0; qc::gitPopSched}
    bind $g <Motion> {qc::gitMotion %W %x %y}
}

# Proxy do widget de texto: detecta qualquer alteração do conteúdo e do
# cursor. O comando original vira ::qc::raw<caminho>; ::qc::_edw aponta
# sempre para o da aba ativa (ver activateTab).
proc qc::installProxy {w} {
    rename $w ::qc::raw$w
    interp alias {} $w {} ::qc::edProxy $w
}

proc qc::edProxy {w args} {
    set op [lindex $args 0]
    if {$op in {insert delete replace}} {
        # linhas tocadas, para o destaque incremental (ver qc::highlight)
        set raw ::qc::raw$w
        if {[catch {
            set n0 [$raw count -lines 1.0 end]
            set l1 [lindex [split [$raw index [lindex $args 1]] .] 0]
            switch -- $op {
                insert {set l2 $l1}
                delete {
                    if {[llength $args] > 3} {error "vários trechos"}
                    set i2 [expr {[llength $args] > 2 ? [lindex $args 2] : "[lindex $args 1] +1c"}]
                    set l2 [lindex [split [$raw index $i2] .] 0]
                }
                replace {set l2 [lindex [split [$raw index [lindex $args 2]] .] 0]}
            }
        }]} {
            set l1 ""
        }
    }
    if {[catch {::qc::raw$w {*}$args} r o]} {
        return -code error -errorcode [dict get $o -errorcode] $r
    }
    if {$op in {insert delete replace} || ($op eq "edit" && [lindex $args 1] in {undo redo})} {
        unset -nocomplain ::qc::TB($w,igact)
    }
    if {$op in {insert delete replace}} {
        if {$l1 eq "" || [catch {$raw count -lines 1.0 end} n1]} {
            hlDirty $w 1 0
        } else {
            # linhas depois do trecho alterado (inalteradas)
            hlDirty $w $l1 [expr {$n1 - ($l2 + $n1 - $n0)}]
        }
    }
    if {$w ne $::qc::ed} {return $r}
    switch -- [lindex $args 0] {
        insert - delete - replace {onChange}
        edit {
            if {[lindex $args 1] in {undo redo}} {onChange}
        }
        mark {
            if {[lindex $args 1] eq "set" && [lindex $args 2] eq "insert"} {onCursor}
        }
    }
    return $r
}

# ---------------------------------------------------------------------------
# Painel lateral: árvore de arquivos da pasta aberta
# ---------------------------------------------------------------------------
# Os itens da árvore têm como id o caminho completo; as subpastas são lidas
# só quando abertas (até lá têm um filho "\x01<caminho>" de marcação).

proc qc::buildSide {} {
    ttk::frame .side
    ttk::frame .side.head -style Head.TFrame
    ttk::label .side.head.l -textvariable ::qc::folderName -style Head.TLabel -anchor w
    ttk::button .side.head.r -text ⟳ -style Head.TButton -takefocus 0 \
        -command qc::refreshFolder
    ttk::button .side.head.x -text ✕ -style Head.TButton -takefocus 0 \
        -command qc::closeFolder
    pack .side.head.x .side.head.r -side right
    pack .side.head.l -side left -fill x -expand 1
    set t [ttk::treeview .side.t -show tree -selectmode browse \
        -yscrollcommand {.side.sy set}]
    ttk::scrollbar .side.sy -orient vertical -command [list $t yview]
    grid .side.head - -sticky ew
    grid $t .side.sy -sticky nsew
    grid columnconfigure .side 0 -weight 1
    grid rowconfigure .side 1 -weight 1
    $t tag configure dir -foreground $::qc::C(uifg)
    bind $t <<TreeviewOpen>> {qc::treeFill [.side.t focus]}
    bind $t <ButtonRelease-1> {qc::treeClick %x %y}
    # duplo clique / Enter: abre o arquivo fixo (fora da pré-visualização)
    bind $t <Double-1> {qc::treeClick %x %y 0}
    bind $t <Return> {qc::treeActivate [.side.t focus] 0}
    bind $t <Button-3> {qc::treePopup %x %y %X %Y}
    bind $t <F2> {qc::treeRename [.side.t focus]}
    bind $t <Delete> {qc::treeDelete [.side.t focus]}
    menu .sidepop -tearoff 0
}

proc qc::treeFill {item} {
    set t .side.t
    if {$item eq "" || ![$t exists $item]} {return}
    set kids [$t children $item]
    if {[llength $kids] == 1 && [string index [lindex $kids 0] 0] eq "\x01"} {
        fillDir $item $item
    }
}

# O painel esconde o que casa com cfg(treehide): padrões glob comparados
# com o nome (ex.: .git, *.o) ou, se tiverem /, com o caminho relativo à
# pasta aberta (ex.: project/target). Os que começam com . só aparecem com
# cfg(treehidden).
proc qc::treeHidden {p} {
    variable cfg
    set tail [file tail $p]
    if {!$cfg(treehidden) && [string index $tail 0] eq "."} {return 1}
    set root [file normalize $cfg(folder)]
    set rel [string range [file normalize $p] [string length $root]+1 end]
    foreach g $cfg(treehide) {
        if {[string match */* $g] ? [string match $g $rel] : [string match $g $tail]} {
            return 1
        }
    }
    return 0
}

# Lista um diretório na árvore (pastas primeiro; veja treeHidden).
proc qc::fillDir {parent dir} {
    variable cfg
    set t .side.t
    $t delete [$t children $parent]
    set dirs {}
    set files {}
    set ps [glob -nocomplain -directory $dir *]
    if {$cfg(treehidden)} {
        lappend ps {*}[glob -nocomplain -types hidden -directory $dir *]
    }
    foreach p $ps {
        if {[file tail $p] in {. ..} || [treeHidden $p]} {continue}
        if {[file isdirectory $p]} {lappend dirs $p} else {lappend files $p}
    }
    foreach p [lsort -dictionary $dirs] {
        $t insert $parent end -id $p -text [file tail $p] -tags dir
        $t insert $p end -id "\x01$p" -text ""
    }
    foreach p [lsort -dictionary $files] {
        $t insert $parent end -id $p -text [file tail $p] -tags file
    }
}

proc qc::treeClick {x y {preview 1}} {
    set t .side.t
    set item [$t identify item $x $y]
    if {$item eq "" || [string match *indicator* [$t identify element $x $y]]} {return}
    if {!$preview} {
        # o duplo clique numa pasta já foi tratado pelos cliques simples
        if {[$t tag has file $item]} {treeActivate $item 0}
        return
    }
    treeActivate $item
}

# Arquivo: abre no editor (em pré-visualização, se preview). Pasta: abre/fecha o nó.
proc qc::treeActivate {item {preview 1}} {
    set t .side.t
    if {$item eq "" || ![$t exists $item]} {return}
    if {[$t tag has dir $item]} {
        set open [expr {![$t item $item -open]}]
        if {$open} {treeFill $item}
        $t item $item -open $open
        return
    }
    if {$item ne $::qc::file || !$preview} {openFile $item $preview}
    focus $::qc::ed
}

# Menu de contexto da árvore. Clique numa pasta cria dentro dela; num
# arquivo, na pasta dele; no vazio, na raiz da pasta aberta.
proc qc::treePopup {x y X Y} {
    variable cfg
    set t .side.t
    if {$cfg(folder) eq ""} {return}
    set item [$t identify item $x $y]
    if {$item ne "" && [string index $item 0] eq "\x01"} {set item ""}
    if {$item ne ""} {
        $t selection set [list $item]
        $t focus $item
        set dir [expr {[$t tag has dir $item] ? $item : [file dirname $item]}]
    } else {
        set dir $cfg(folder)
    }
    set m .sidepop
    $m delete 0 end
    $m add command -label "Novo arquivo…" -command [list qc::treeNew file $dir]
    $m add command -label "Nova pasta…" -command [list qc::treeNew dir $dir]
    $m add separator
    set st [expr {$item eq "" ? "disabled" : "normal"}]
    $m add command -label "Renomear…" -accelerator F2 \
        -command [list qc::treeRename $item] -state $st
    $m add command -label "Mover…" -command [list qc::treeMove $item] -state $st
    $m add command -label "Excluir" -accelerator Del \
        -command [list qc::treeDelete $item] -state $st
    $m add separator
    $m add command -label "Atualizar" -command qc::refreshFolder
    tk_popup $m $X $Y
}

# Pede um nome num diálogo pequeno; devolve "" se cancelado. sel = quantos
# caracteres deixar selecionados (padrão: tudo).
proc qc::askName {title label {init ""} {sel end}} {
    set w .ask
    destroy $w
    toplevel $w -background $::qc::C(ui)
    wm title $w $title
    wm transient $w .
    wm resizable $w 0 0
    ttk::frame $w.f -padding 10
    ttk::label $w.f.l -text $label
    ttk::entry $w.f.e -width 44
    ttk::frame $w.f.b
    ttk::button $w.f.b.ok -text OK -command {set ::qc::askDone 1}
    ttk::button $w.f.b.c -text Cancelar -command {set ::qc::askDone 0}
    pack $w.f -fill both -expand 1
    pack $w.f.l -anchor w
    pack $w.f.e -fill x -pady 6
    pack $w.f.b -anchor e
    pack $w.f.b.c $w.f.b.ok -side right -padx {6 0}
    bind $w <Return> {set ::qc::askDone 1}
    bind $w <Escape> {set ::qc::askDone 0}
    wm protocol $w WM_DELETE_WINDOW {set ::qc::askDone 0}
    $w.f.e insert 0 $init
    $w.f.e selection range 0 $sel
    $w.f.e icursor $sel
    wm geometry $w +[expr {[winfo rootx .] + 200}]+[expr {[winfo rooty .] + 120}]
    set ::qc::askDone 0
    focus $w.f.e
    catch {grab $w}
    tkwait variable ::qc::askDone
    set res [expr {$::qc::askDone ? [string trim [$w.f.e get]] : ""}]
    destroy $w
    return $res
}

# Nome válido para um item dentro de dir: sem barras, não vazio, inexistente.
proc qc::checkNewName {dir name} {
    if {$name in {"" . ..} || [string match */* $name]} {
        return "Nome inválido."
    }
    if {[file exists [file join $dir $name]]} {
        return "Já existe \"$name\" em [file tail $dir]."
    }
    return ""
}

proc qc::treeError {msg {detail ""}} {
    tk_messageBox -parent . -icon error -title qconsole -message $msg -detail $detail
}

# Cria um arquivo (e abre no editor) ou uma pasta dentro de dir.
proc qc::treeNew {kind dir} {
    set title [expr {$kind eq "file" ? "Novo arquivo" : "Nova pasta"}]
    set name [askName $title "Nome (em [file tail $dir]):"]
    if {$name eq ""} {return}
    set err [checkNewName $dir $name]
    if {$err ne ""} {treeError $err; return}
    set path [file join $dir $name]
    if {[catch {
        if {$kind eq "file"} {close [open $path {WRONLY CREAT EXCL}]} else {file mkdir $path}
    } err]} {
        treeError "Não foi possível criar \"$name\"." $err
        return
    }
    refreshFolder
    treeShow $path
    if {$kind eq "file"} {openFile $path; focus $::qc::ed}
}

# Abre as pastas acima de path na árvore e o seleciona.
proc qc::treeShow {path} {
    variable cfg
    set t .side.t
    set root [file normalize $cfg(folder)]
    if {[string first $root/ $path] != 0} {return}
    set p $root
    foreach part [lrange [file split [string range $path [string length $root]+1 end]] 0 end-1] {
        set p [file join $p $part]
        if {![$t exists $p]} {return}
        treeFill $p
        $t item $p -open 1
    }
    if {[$t exists $path]} {
        $t selection set [list $path]
        $t focus $path
        $t see $path
    }
}

# Um arquivo/pasta mudou de lugar: atualiza abas e arquivos recentes.
proc qc::pathMoved {old new} {
    variable TB
    variable cfg
    # abas abertas do arquivo (ou de arquivos dentro da pasta)
    foreach w $::qc::tabs {
        set f $TB($w,file)
        if {$f eq $old || [string first $old/ $f] == 0} {
            set TB($w,file) $new[string range $f [string length $old] end]
            if {$w eq $::qc::ed} {
                variable file $TB($w,file)
                set id [langForFile $file "" 1]
                if {$id ne "" && $id ne $::qc::lang} {setLang $id}
            }
        }
    }
    set l {}
    foreach f $cfg(recent) {
        if {$f eq $old || [string first $old/ $f] == 0} {
            set f $new[string range $f [string length $old] end]
        }
        lappend l $f
    }
    set cfg(recent) $l
    updateRecentMenu
    updateTitle
}

# F2 / menu: renomeia arquivo ou pasta, atualizando abas e recentes.
proc qc::treeRename {item} {
    set t .side.t
    if {![treeItemOk $item]} {return}
    set old $item
    set dir [file dirname $old]
    set tail [file tail $old]
    set ext [file extension $tail]
    set sel [expr {[file isfile $old] && $ext ne "" && $ext ne $tail
        ? [string length $tail] - [string length $ext] : "end"}]
    set name [askName Renomear "Novo nome:" $tail $sel]
    if {$name eq "" || $name eq $tail} {return}
    set err [checkNewName $dir $name]
    if {$err ne ""} {treeError $err; return}
    set new [file join $dir $name]
    set wasOpen [expr {[$t tag has dir $old] && [$t item $old -open]}]
    if {[catch {file rename $old $new} err]} {
        treeError "Não foi possível renomear \"$tail\"." $err
        return
    }
    pathMoved $old $new
    refreshFolder
    if {$wasOpen && [$t exists $new]} {treeFill $new; $t item $new -open 1}
    treeShow $new
    set ::qc::status "Renomeado: $tail → $name"
}

proc qc::treeItemOk {item} {
    expr {$item ne "" && [.side.t exists $item] && [string index $item 0] ne "\x01"}
}

# Move o arquivo/pasta para outra pasta (escolhida no seletor).
proc qc::treeMove {item} {
    if {![treeItemOk $item]} {return}
    set tail [file tail $item]
    set dest [chooseDir "Mover \"$tail\" para" [file dirname $item]]
    if {$dest eq "" || $dest eq [file dirname $item]} {return}
    if {$dest eq $item || [string first $item/ $dest] == 0} {
        treeError "Não dá para mover uma pasta para dentro dela mesma."
        return
    }
    set err [checkNewName $dest $tail]
    if {$err ne ""} {treeError $err; return}
    set new [file join $dest $tail]
    if {[catch {file rename $item $new} err]} {
        treeError "Não foi possível mover \"$tail\"." $err
        return
    }
    pathMoved $item $new
    refreshFolder
    treeShow $new
    set ::qc::status "Movido: $tail → $dest"
}

# Exclui (para a lixeira, se houver gio) o arquivo/pasta, depois de confirmar.
# Abas dos arquivos excluídos são fechadas; as com alterações ficam abertas.
proc qc::treeDelete {item} {
    variable TB
    variable cfg
    if {![treeItemOk $item]} {return}
    set tail [file tail $item]
    set isDir [file isdirectory $item]
    set trash [expr {[auto_execok gio] ne ""}]
    set what [expr {$isDir ? "a pasta \"$tail\" e tudo dentro dela" : "\"$tail\""}]
    set where [expr {$trash ? "para a lixeira" : "definitivamente"}]
    set r [tk_messageBox -parent . -icon warning -type okcancel -default cancel \
        -title Excluir -message "Excluir $what?" -detail "Será movido $where.\n$item"]
    if {$r ne "ok"} {return}
    if {$trash && [catch {exec gio trash -- $item} err]} {
        set r [tk_messageBox -parent . -icon warning -type okcancel -default cancel \
            -title Excluir -message "Não foi possível mover para a lixeira.\
                Excluir definitivamente?" -detail [string trim $err]]
        if {$r ne "ok"} {return}
        set trash 0
    }
    if {!$trash && [catch {file delete -force -- $item} err]} {
        treeError "Não foi possível excluir \"$tail\"." $err
        return
    }
    foreach w $::qc::tabs {
        set f $TB($w,file)
        if {($f eq $item || [string first $item/ $f] == 0) && ![$w edit modified]} {
            closeTab $w
        }
    }
    set l {}
    foreach f $cfg(recent) {
        if {$f ne $item && [string first $item/ $f] != 0} {lappend l $f}
    }
    set cfg(recent) $l
    updateRecentMenu
    refreshFolder
    set ::qc::status "Excluído: $tail"
}

# Seletor de pasta/arquivo próprio. Digitar filtra a lista (trecho do nome
# ou letras na ordem, sem diferenciar maiúsculas); ↑/↓ escolhem, Tab entra
# na pasta escolhida, Backspace com o filtro vazio sobe, Esc limpa o filtro
# (ou cancela). Pasta: "Abrir" (Enter) usa a pasta escolhida, ou a atual se
# nenhuma estiver; duplo clique entra. Arquivo (files=1): Enter/duplo
# clique entra na pasta ou abre o arquivo.
proc qc::chooseDir {title {init ""} {files 0}} {
    variable C
    variable CD
    set w .cdir
    destroy $w
    if {$init eq "" || ![file isdirectory $init]} {set init [pwd]}
    set CD(path) [file normalize $init]
    set CD(files) $files
    set CD(hidden) 0
    set CD(done) 0
    set CD(filter) ""
    set CD(all) {}
    set CD(shown) {}
    toplevel $w -background $C(ui)
    wm title $w $title
    wm transient $w .
    ttk::frame $w.f -padding 10
    ttk::frame $w.f.top
    ttk::button $w.f.top.up -text ↑ -width 3 -command qc::cdUp
    ttk::entry $w.f.top.e -textvariable ::qc::CD(path)
    pack $w.f.top.up -side left
    pack $w.f.top.e -side left -fill x -expand 1 -padx {6 0}
    ttk::frame $w.f.flt
    ttk::label $w.f.flt.l -text "Filtrar:"
    ttk::entry $w.f.flt.e -textvariable ::qc::CD(filter)
    ttk::label $w.f.flt.n -foreground #8a8a8a -width 12 -anchor e
    pack $w.f.flt.l -side left
    pack $w.f.flt.e -side left -fill x -expand 1 -padx {6 6}
    pack $w.f.flt.n -side left
    listbox $w.f.l -font TkDefaultFont -background $C(field) -foreground $C(edfg) \
        -selectbackground $C(sel) -selectforeground #ffffff -bd 0 \
        -highlightthickness 0 -activestyle none -exportselection 0 \
        -yscrollcommand [list $w.f.sy set]
    ttk::scrollbar $w.f.sy -orient vertical -command [list $w.f.l yview]
    ttk::label $w.f.hint -foreground #8a8a8a -text [expr {$files
        ? "Digite para filtrar · Enter abre (pasta: entra) · Tab entra · Backspace sobe"
        : "Digite para filtrar · Tab/duplo clique entra · Enter abre a escolhida (ou a atual)"}]
    ttk::frame $w.f.b
    ttk::checkbutton $w.f.b.h -text "Mostrar ocultos" -variable ::qc::CD(hidden) \
        -command {qc::cdGo $::qc::CD(path)}
    ttk::button $w.f.b.ok -text Abrir -command qc::cdOk
    ttk::button $w.f.b.c -text Cancelar -command {set ::qc::CD(done) 1}
    pack $w.f.b.h -side left
    pack $w.f.b.c $w.f.b.ok -side right -padx {6 0}
    grid $w.f.top - -sticky ew -pady {0 6}
    grid $w.f.flt - -sticky ew -pady {0 6}
    grid $w.f.l $w.f.sy -sticky nsew
    grid $w.f.hint - -sticky w -pady {4 0}
    grid $w.f.b - -sticky ew -pady {6 0}
    grid columnconfigure $w.f 0 -weight 1
    grid rowconfigure $w.f 2 -weight 1
    pack $w.f -fill both -expand 1
    bind $w.f.l <Double-1> {if {$::qc::CD(files)} {qc::cdActivate} else {qc::cdEnter}}
    bind $w.f.l <Right> {qc::cdEnter}
    bind $w.f.l <Left> {qc::cdUp}
    bind $w.f.l <Return> {qc::cdActivate; break}
    # teclas digitadas na lista vão para o filtro
    bind $w.f.l <KeyPress> {qc::cdListKey %K %A %s}
    set fe $w.f.flt.e
    bind $fe <Down> {qc::cdMove 1; break}
    bind $fe <Up> {qc::cdMove -1; break}
    bind $fe <Next> {qc::cdMove 10; break}
    bind $fe <Prior> {qc::cdMove -10; break}
    bind $fe <Return> {qc::cdActivate; break}
    bind $fe <KP_Enter> {qc::cdActivate; break}
    bind $fe <Tab> {qc::cdEnter; break}
    bind $fe <BackSpace> {if {$::qc::CD(filter) eq ""} {qc::cdUp; break}}
    bind $w.f.top.e <Return> {qc::cdPathEntered; break}
    bind $w <Escape> {
        if {$::qc::CD(filter) ne ""} {set ::qc::CD(filter) ""} else {set ::qc::CD(done) 1}
    }
    wm protocol $w WM_DELETE_WINDOW {set ::qc::CD(done) 1}
    wm geometry $w 600x460+[expr {[winfo rootx .] + 120}]+[expr {[winfo rooty .] + 80}]
    trace add variable ::qc::CD(filter) write qc::cdFilterTrace
    cdGo $CD(path)
    focus $fe
    catch {grab $w}
    set CD(result) ""
    tkwait variable ::qc::CD(done)
    trace remove variable ::qc::CD(filter) write qc::cdFilterTrace
    destroy $w
    return $CD(result)
}

# Seletor de arquivo (mesmo diálogo, listando também os arquivos).
proc qc::chooseFile {title {init ""}} {
    return [chooseDir $title $init 1]
}

proc qc::cdFilterTrace {args} {cdFilter}

proc qc::cdGo {dir {select ""}} {
    variable CD
    set dir [file normalize $dir]
    if {![file isdirectory $dir]} {bell; return}
    set CD(path) $dir
    set types [expr {$CD(files) ? {d f} : {d}}]
    set all {}
    foreach tp $types {
        set names {}
        foreach p [glob -nocomplain -types $tp -directory $dir *] {lappend names [file tail $p]}
        if {$CD(hidden)} {
            foreach p [glob -nocomplain -types [list $tp hidden] -directory $dir *] {
                set n [file tail $p]
                if {$n ni {. ..}} {lappend names $n}
            }
        }
        foreach n [lsort -dictionary -unique $names] {lappend all [list $n [expr {$tp eq "d"}]]}
    }
    set CD(all) $all
    set CD(select) $select
    # entrar numa pasta limpa o filtro (o trace redesenha a lista)
    if {$CD(filter) ne ""} {set CD(filter) ""} else {cdFilter}
}

# Lista filtrada: primeiro os que contêm o texto, depois os que têm as
# letras na ordem.
proc qc::cdFilter {} {
    variable CD
    set l .cdir.f.l
    if {![winfo exists $l]} {return}
    set f [string tolower $CD(filter)]
    if {$f eq ""} {
        set shown $CD(all)
    } else {
        set fuzzy [join [lmap c [split $f ""] {string map {\\ \\\\ * \\* ? \\? [ \\[ ] \\]} $c}] *]
        set a {}
        set b {}
        foreach e $CD(all) {
            set n [string tolower [lindex $e 0]]
            if {[string first $f $n] >= 0} {
                lappend a $e
            } elseif {[string match *$fuzzy* $n]} {
                lappend b $e
            }
        }
        set shown [concat $a $b]
    }
    set CD(shown) $shown
    $l delete 0 end
    foreach e $shown {
        lassign $e n isdir
        $l insert end [expr {$isdir && $CD(files) ? "$n/" : $n}]
        if {$isdir && $CD(files)} {$l itemconfigure end -foreground #8fb4e0}
    }
    .cdir.f.flt.n configure -text [expr {$f eq "" ? "[llength $shown] itens"
        : "[llength $shown] de [llength $CD(all)]"}]
    $l selection clear 0 end
    set i -1
    if {$CD(select) ne ""} {
        set i [lsearch -exact -index 0 $shown $CD(select)]
        set CD(select) ""
    }
    if {$f ne "" && [llength $shown]} {
        # com filtro, o primeiro fica escolhido: Enter usa ele
        if {$i < 0} {set i 0}
        $l selection set $i
    } elseif {$i < 0 && [llength $shown]} {
        # sem filtro nada fica selecionado: "Abrir" logo após entrar abre a
        # pasta atual
        set i 0
    }
    if {$i >= 0} {
        $l activate $i
        $l see $i
    }
}

proc qc::cdMove {d} {
    set l .cdir.f.l
    set n [$l size]
    if {!$n} {return}
    # sem seleção, a 1ª seta escolhe o item ativo
    set cur [lindex [$l curselection] 0]
    set i [expr {$cur eq "" ? [$l index active] : $cur + $d}]
    set i [expr {max(0, min($n - 1, $i))}]
    $l selection clear 0 end
    $l selection set $i
    $l activate $i
    $l see $i
}

proc qc::cdListKey {K A s} {
    variable CD
    if {$s & 0x0C} {return}
    if {$A ne "" && [string is print $A] && $K ni {Return Tab}} {
        append CD(filter) $A
        focus .cdir.f.flt.e
        .cdir.f.flt.e icursor end
    } elseif {$K eq "BackSpace"} {
        if {$CD(filter) eq ""} {
            cdUp
        } else {
            set CD(filter) [string range $CD(filter) 0 end-1]
        }
    }
}

# Item escolhido: {nome pasta?} ou "".
proc qc::cdCurrent {} {
    variable CD
    set l .cdir.f.l
    set i [lindex [$l curselection] 0]
    if {$i eq ""} {
        if {$CD(filter) eq "" && !$CD(files)} {return ""}
        set i [$l index active]
    }
    if {$i eq "" || $i >= [llength $CD(shown)]} {return ""}
    return [lindex $CD(shown) $i]
}

proc qc::cdUp {} {
    variable CD
    cdGo [file dirname $CD(path)] [file tail $CD(path)]
}

proc qc::cdEnter {} {
    variable CD
    set e [cdCurrent]
    if {$e eq "" || ![lindex $e 1]} {bell; return}
    cdGo [file join $CD(path) [lindex $e 0]]
}

# Enter (e duplo clique no seletor de arquivo): pasta entra, arquivo abre;
# no seletor de pasta, abre a escolhida.
proc qc::cdActivate {} {
    variable CD
    set e [cdCurrent]
    if {$CD(files)} {
        if {$e eq ""} {bell; return}
        if {[lindex $e 1]} {cdEnter} else {cdOk}
        return
    }
    cdOk
}

# Caminho digitado no campo de cima: pasta navega; arquivo abre.
proc qc::cdPathEntered {} {
    variable CD
    set p [file normalize $CD(path)]
    if {$CD(files) && [file isfile $p]} {
        set CD(result) $p
        set CD(done) 1
        return
    }
    cdGo $p
}

proc qc::cdOk {} {
    variable CD
    set e [cdCurrent]
    if {$CD(files)} {
        if {$e eq "" || [lindex $e 1]} {bell; return}
        set CD(result) [file join $CD(path) [lindex $e 0]]
    } else {
        set CD(result) [expr {$e eq "" ? $CD(path) : [file join $CD(path) [lindex $e 0]]}]
    }
    set CD(done) 1
}

proc qc::openFolder {{dir ""}} {
    variable cfg
    if {$dir eq ""} {
        set opts {""}
        foreach d [list $cfg(folder) $cfg(lastdir)] {
            if {$d ne "" && [file isdirectory $d]} {lappend opts $d; break}
        }
        set dir [chooseDir "Abrir pasta" [lindex $opts end]]
        if {$dir eq ""} {
            if {$cfg(folder) eq ""} {set cfg(sidebar) 0}
            return
        }
    }
    if {![file isdirectory $dir]} {
        treeError "A pasta não existe mais." $dir
        set cfg(recentdirs) [lsearch -all -inline -not -exact $cfg(recentdirs) $dir]
        updateRecentMenu
        return
    }
    set dir [file normalize $dir]
    # outra pasta com algo já aberto: nesta janela (fechando os arquivos da
    # pasta anterior) ou numa nova janela
    if {$dir ne $cfg(folder) && ($cfg(folder) ne "" || [fileTabs] ne "")} {
        switch -- [askFolderWhere $dir] {
            new {newWindow $dir; return}
            same {if {![closeFolderTabs]} {return}}
            default {return}
        }
    }
    set cfg(folder) $dir
    set cfg(lastdir) $cfg(folder)
    set ::qc::folderName [file tail $cfg(folder)]
    addRecentDir $cfg(folder)
    fillDir {} $cfg(folder)
    showSide 1
    treeReveal
    if {$cfg(autocomp)} {projIndexStart}
}

proc qc::closeFolder {} {
    variable cfg
    if {![closeFolderTabs]} {return}
    set cfg(folder) ""
    projIndexClear
    .side.t delete [.side.t children {}]
    showSide 0
}

# Abas com arquivo (não "Sem título").
proc qc::fileTabs {} {
    set l {}
    foreach w $::qc::tabs {
        if {$::qc::TB($w,file) ne ""} {lappend l $w}
    }
    return $l
}

# Fecha as abas dos arquivos da pasta aberta (perguntando pelos modificados).
# 0 se o usuário cancelou.
proc qc::closeFolderTabs {} {
    variable cfg
    if {$cfg(folder) eq ""} {return 1}
    set root [file normalize $cfg(folder)]/
    foreach w [fileTabs] {
        if {![winfo exists $w]} {continue}
        if {[string first $root $::qc::TB($w,file)] == 0 && ![closeTab $w]} {
            return 0
        }
    }
    return 1
}

# Pergunta onde abrir a pasta: same, new ou "" (cancelado).
proc qc::askFolderWhere {dir} {
    set w .askdir
    destroy $w
    toplevel $w -background $::qc::C(ui)
    wm title $w "Abrir pasta"
    wm transient $w .
    wm resizable $w 0 0
    ttk::frame $w.f -padding 12
    ttk::label $w.f.l -text "Abrir \"[file tail $dir]\" em qual janela?"
    set cur $::qc::cfg(folder)
    set det [expr {$cur ne ""
        ? "Nesta janela, os arquivos de \"[file tail $cur]\" são fechados."
        : "Os arquivos abertos continuam nesta janela."}]
    ttk::label $w.f.d -text $det -foreground $::qc::C(uifg)
    ttk::frame $w.f.b
    ttk::button $w.f.b.same -text "Nesta janela" -command {set ::qc::askDone same}
    ttk::button $w.f.b.new -text "Nova janela" -command {set ::qc::askDone new}
    ttk::button $w.f.b.c -text Cancelar -command {set ::qc::askDone ""}
    pack $w.f -fill both -expand 1
    pack $w.f.l -anchor w
    pack $w.f.d -anchor w -pady {4 10}
    pack $w.f.b -anchor e
    pack $w.f.b.c $w.f.b.new $w.f.b.same -side right -padx {6 0}
    bind $w <Return> {set ::qc::askDone same}
    bind $w <Escape> {set ::qc::askDone ""}
    wm protocol $w WM_DELETE_WINDOW {set ::qc::askDone ""}
    wm geometry $w +[expr {[winfo rootx .] + 200}]+[expr {[winfo rooty .] + 120}]
    set ::qc::askDone ""
    focus $w.f.b.same
    catch {grab $w}
    tkwait variable ::qc::askDone
    set res $::qc::askDone
    destroy $w
    return $res
}

# Abre outra instância do editor com a pasta dir.
proc qc::newWindow {dir} {
    variable cfg
    # a nova instância lê a configuração: grava o estado atual antes
    saveCfg
    if {[catch {exec [info nameofexecutable] $::qc::scriptPath $dir &} err]} {
        treeError "Não foi possível abrir uma nova janela." $err
        return
    }
    addRecentDir $dir
    set ::qc::status "Pasta aberta em nova janela: $dir"
}

# Relê a pasta, mantendo abertas as subpastas que estavam abertas.
proc qc::refreshFolder {} {
    variable cfg
    if {$cfg(folder) eq "" || ![file isdirectory $cfg(folder)]} {return}
    set t .side.t
    set open {}
    set stack [$t children {}]
    while {[llength $stack]} {
        set stack [lassign $stack i]
        if {[$t item $i -open]} {
            lappend open $i
            lappend stack {*}[$t children $i]
        }
    }
    set sel [$t selection]
    set top [$t identify item 5 5]
    fillDir {} $cfg(folder)
    foreach i $open {
        if {[$t exists $i]} {fillDir $i $i; $t item $i -open 1}
    }
    set keep {}
    foreach i $sel {if {[$t exists $i]} {lappend keep $i}}
    $t selection set $keep
    if {$top ne "" && [$t exists $top]} {$t see $top}
    if {$cfg(autocomp) || $::qc::PS(root) ne ""} {projIndexStart}
}

# Seleciona na árvore o arquivo aberto no editor (abrindo as pastas dele).
proc qc::treeReveal {} {
    variable cfg
    variable file
    set t .side.t
    if {$file eq "" || $cfg(folder) eq "" || ".side" ni [.hp panes]} {return}
    set root [file normalize $cfg(folder)]
    if {[string first $root/ $file] != 0} {
        $t selection set {}
        return
    }
    set p $root
    foreach part [lrange [file split [string range $file [string length $root]+1 end]] 0 end-1] {
        set p [file join $p $part]
        if {![$t exists $p]} {return}
        treeFill $p
        $t item $p -open 1
    }
    if {[$t exists $file]} {
        $t selection set [list $file]
        $t focus $file
        $t see $file
    }
}

proc qc::showSide {on} {
    variable cfg
    set cfg(sidebar) $on
    set shown [expr {".side" in [.hp panes]}]
    if {$on && !$shown} {
        .hp insert 0 .side -weight 0
        update idletasks
        catch {.hp sashpos 0 $cfg(sidew)}
        # tclint-disable-next-line command-args
        after idle [list catch [list .hp sashpos 0 $cfg(sidew)]]
    } elseif {!$on && $shown} {
        catch {set cfg(sidew) [.hp sashpos 0]}
        .hp forget .side
    }
}

# Ctrl+B / Exibir > Painel de arquivos
proc qc::toggleSide {} {
    variable cfg
    set cfg(sidebar) [expr {!$cfg(sidebar)}]
    applySide
}

proc qc::applySide {} {
    variable cfg
    if {!$cfg(sidebar)} {
        showSide 0
    } elseif {$cfg(folder) eq "" || ![file isdirectory $cfg(folder)]} {
        openFolder
    } else {
        if {![llength [.side.t children {}]]} {openFolder $cfg(folder)}
        showSide 1
        treeReveal
    }
}

# ---------------------------------------------------------------------------
# Comandos do projeto (arquivo .qconsole)
# ---------------------------------------------------------------------------
# Um arquivo .qconsole na raiz do projeto define comandos (nome {comando}).
# Ctrl+Alt+R executa o primeiro; Ctrl+R continua executando o arquivo atual
# e Ctrl+Shift+R a seleção. O comando roda com "sh -c" na pasta do
# .qconsole; %F vira o arquivo aberto no editor e %R a raiz do projeto.

set qc::projName .qconsole

# Procura o .qconsole subindo a partir da pasta do arquivo atual e da pasta
# aberta no painel lateral.
proc qc::projectFile {} {
    variable file
    variable cfg
    set starts {}
    if {$file ne ""} {lappend starts [file dirname $file]}
    if {$cfg(folder) ne ""} {lappend starts $cfg(folder)}
    foreach d $starts {
        while 1 {
            set f [file join $d $::qc::projName]
            if {[file isfile $f]} {return $f}
            set up [file dirname $d]
            if {$up eq $d} {break}
            set d $up
        }
    }
    return ""
}

# Variáveis de ambiente do repositório: .tcode-env, procurado subindo a
# partir da pasta de trabalho. É relido a cada execução (programa, comando
# do projeto, linter, formatador, terminal), então editar o arquivo vale
# na próxima execução. É um script sh (veja envLoad), por exemplo:
#   # comentário
#   JAVA_HOME=/opt/jdk-21
#   export PATH=$JAVA_HOME/bin:$PATH
#   export CHEZSCHEMELIBDIRS=$CHEZSCHEMELIBDIRS:`pwd`/lib
set qc::envName .tcode-env

proc qc::envFile {dir} {
    if {$dir eq ""} {return ""}
    set d [file normalize $dir]
    while 1 {
        set f [file join $d $::qc::envName]
        if {[file isfile $f]} {return $f}
        set up [file dirname $d]
        if {$up eq $d} {return ""}
        set d $up
    }
}

# Pasta de referência quando não há outra: a do arquivo atual, a pasta
# aberta ou a pasta corrente.
proc qc::envDir {} {
    if {$::qc::file ne ""} {return [file dirname [file normalize $::qc::file]]}
    if {$::qc::cfg(folder) ne ""} {return $::qc::cfg(folder)}
    return [pwd]
}

# Expande $VAR e ${VAR} com o ambiente em vars (dict) ou ::env.
proc qc::envExpand {s vars} {
    set out ""
    while {[regexp -indices {\$(?:\{([A-Za-z_][A-Za-z0-9_]*)\}|([A-Za-z_][A-Za-z0-9_]*))} $s m a b]} {
        append out [string range $s 0 [lindex $m 0]-1]
        set r [expr {[lindex $a 0] >= 0 ? $a : $b}]
        set n [string range $s {*}$r]
        if {[dict exists $vars $n]} {
            append out [dict get $vars $n]
        } elseif {[info exists ::env($n)]} {
            append out $::env($n)
        }
        set s [string range $s [lindex $m 1]+1 end]
    }
    return $out$s
}

# Leitor simples (sem sh): NOME=valor, export opcional, # comentários,
# $VAR/${VAR}, aspas duplas (com \n \t \" \\) e simples (literal).
# Retorna {nome valor ...} na ordem; linhas inválidas são ignoradas e
# relatadas na barra de status.
proc qc::envParse {path} {
    set vars [dict create]
    set bad {}
    set n 0
    foreach l [split [readFile $path] \n] {
        incr n
        set l [string trim $l]
        if {$l eq "" || [string index $l 0] eq "#"} {continue}
        if {![regexp {^(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*)$} $l -> k v]} {
            lappend bad $n
            continue
        }
        set q [string index $v 0]
        if {$q eq "'" && [regexp {^'([^']*)'\s*(?:#.*)?$} $v -> v]} {
        } elseif {$q eq "\"" && [regexp {^"((?:[^"\\]|\\.)*)"\s*(?:#.*)?$} $v -> v]} {
            set v [envExpand [string map {\\n \n \\t \t \\\" \" \\\\ \\ \\$ \x00} $v] $vars]
            set v [string map {\x00 $} $v]
        } elseif {$q ne "'" && $q ne "\""} {
            regsub {\s+#.*$} $v "" v
            set v [envExpand $v $vars]
        } else {
            lappend bad $n
            continue
        }
        dict set vars $k $v
    }
    if {[llength $bad]} {
        set ::qc::status "$path: linha(s) ignorada(s): [join $bad {, }]"
    }
    return $vars
}

# Variáveis do .tcode-env: com sh disponível, o próprio sh lê o arquivo
# (na pasta dele, com set -a), então vale tudo que vale no shell: `pwd`,
# $(...), ${VAR:-padrão}, if... O resultado fica guardado até o arquivo
# mudar. Sem sh (Windows), usa o leitor simples de envParse.
proc qc::envLoad {f} {
    variable envCache
    if {[catch {list [file mtime $f] [file size $f]} stamp]} {return {}}
    if {[info exists envCache($f)] && [lindex $envCache($f) 0] eq $stamp} {
        return [lindex $envCache($f) 1]
    }
    if {$::tcl_platform(platform) eq "windows" || [auto_execok sh] eq ""} {
        set vars [envParse $f]
    } else {
        set sc {cd "$1" || exit 1
set -a
. "$2" >&2 || exit 1
printf '\036\036'
exec awk 'BEGIN { for (k in ENVIRON) printf "%s\037%s\036", k, ENVIRON[k] }'}
        if {[catch {exec sh -c $sc sh [file dirname $f] $f << "" 2>@1} out]} {
            set envCache($f) [list $stamp {}]
            set msg [string trim [regsub {child process exited abnormally$} $out ""]]
            set ::qc::status "Erro no $f: [lindex [split $msg \n] 0]"
            return {}
        }
        set i [string first \036\036 $out]
        set msg [string trim [string range $out 0 $i-1]]
        if {$msg ne ""} {set ::qc::status "$f: [lindex [split $msg \n] 0]"}
        set vars [dict create]
        foreach rec [split [string range $out $i+2 end] \036] {
            set j [string first \037 $rec]
            if {$j < 1} {continue}
            set k [string range $rec 0 $j-1]
            set v [string range $rec $j+1 end]
            if {$k in {PWD OLDPWD SHLVL _}} {continue}
            # só o que o arquivo criou ou mudou
            if {[info exists ::env($k)] && $::env($k) eq $v} {continue}
            dict set vars $k $v
        }
    }
    set envCache($f) [list $stamp $vars]
    return $vars
}

# Executa script (no contexto de quem chamou) com o ambiente acrescido do
# .tcode-env encontrado a partir de dir; o ambiente é restaurado depois.
# Os processos iniciados dentro do script herdam essas variáveis.
proc qc::withEnv {dir script} {
    if {$dir eq ""} {set dir [envDir]}
    set f [envFile $dir]
    if {$f eq "" || [catch {envLoad $f} vars]} {
        if {$f ne ""} {set ::qc::status "Erro ao ler $f: $vars"}
        return [uplevel 1 $script]
    }
    set saved {}
    dict for {k v} $vars {
        lappend saved $k [info exists ::env($k)] \
            [expr {[info exists ::env($k)] ? $::env($k) : ""}]
        set ::env($k) $v
    }
    # o PATH pode ter mudado: descarta o cache do auto_execok
    if {[dict exists $vars PATH]} {array unset ::auto_execs}
    try {
        return [uplevel 1 $script]
    } finally {
        foreach {k had v} $saved {
            if {$had} {set ::env($k) $v} else {unset -nocomplain ::env($k)}
        }
        if {[dict exists $vars PATH]} {array unset ::auto_execs}
    }
}

# Lê os comandos (dicionário nome -> comando); linhas com # são comentários.
proc qc::projectCmds {pf} {
    set lines {}
    foreach l [split [readFile $pf] \n] {
        if {![regexp {^\s*#} $l]} {lappend lines $l}
    }
    set d [join $lines \n]
    if {[catch {dict size $d}]} {
        error "formato inválido: use uma linha por comando, como  run {sbt run}"
    }
    return $d
}

# Ctrl+Alt+R: comando principal do projeto, ou o arquivo atual se não houver.
proc qc::runMain {} {
    set pf [projectFile]
    if {$pf eq ""} {
        run 0
        return
    }
    if {[catch {projectCmds $pf} cmds]} {
        clearConsole
        conAppend "$pf: $cmds\n" stderr
        return
    }
    if {![dict size $cmds]} {
        run 0
        return
    }
    runProject $pf [lindex [dict keys $cmds] 0]
}

proc qc::shQuote {s} {
    return '[string map {' '\''} $s]'
}

proc qc::runProject {pf name} {
    variable R
    variable cfg
    variable ed
    variable file
    if {[info exists R(fd)]} {
        set ::qc::status "Já existe uma execução em andamento (Ctrl+Break para interromper)"
        return
    }
    if {[catch {projectCmds $pf} cmds] || ![dict exists $cmds $name]} {
        conAppend "$pf: comando \"$name\" não encontrado\n" stderr
        return
    }
    # o build lê do disco: salva antes os arquivos abertos modificados
    foreach w $::qc::tabs {
        set f $::qc::TB($w,file)
        if {$f ne "" && [$w edit modified] && ![saveTo $f $w]} {return}
    }
    set root [file dirname [file normalize $pf]]
    set cmd [string map [list %F [shQuote $file] %R [shQuote $root]] [dict get $cmds $name]]
    if {$cfg(autoclear)} {clearConsole}
    ::qc::_edw tag remove errline 1.0 end
    ::qc::_edw tag remove warnline 1.0 end
    qc::clearLineMsgs
    if {$::tcl_platform(platform) eq "windows"} {
        set argv [list cmd /c $cmd]
    } else {
        set argv [list sh -c $cmd]
    }
    lassign [chan pipe] er ew
    set old [pwd]
    catch {cd $root}
    set rc [withEnv $root {catch {open |[list {*}$argv 2>@ $ew] r+} fd}]
    cd $old
    if {$rc} {
        close $er; close $ew
        conAppend "Erro ao executar \"$cmd\": $fd\n" stderr
        return
    }
    close $ew
    catch {chan close $fd write}
    foreach c [list $fd $er] {
        fconfigure $c -blocking 0 -buffering none -translation auto
        setEncoding $c
    }
    array set R [list fd $fd er $er open 2 t0 [clock milliseconds] lang $::qc::lang \
        killed 0 pend "" sgr {} pid [lindex [pid $fd] 0] proj $root]
    chan event $fd readable [list qc::onStdout $fd]
    chan event $er readable [list qc::onStderr $er]
    conAppend "▶ [join [list "$name: [dict get $cmds $name]" [file tail $root] \
    [clock format [clock seconds] -format %H:%M:%S]] {  ·  }]\n" info
    set R(scan) [$::qc::con index end-1c]
    setRunning 1
    set ::qc::status "Executando $name…"
}

# Transforma em links as referências arquivo:linha[:coluna] das linhas
# completas da saída de um comando do projeto (ex.: erros do sbt/scalac).
proc qc::projScan {} {
    variable R
    variable con
    variable linkSeq
    set stop [$con index "end-1c linestart"]
    set i $R(scan)
    set re {((?:[A-Za-z]:)?[^\s:"'()\[\]<>]*[A-Za-z0-9_]\.[A-Za-z0-9]+):([0-9]+)(?::([0-9]+))?}
    while {[$con compare $i < $stop]} {
        set line [$con get $i "$i lineend"]
        set l [lindex [split $i .] 0]
        foreach {m f n c} [regexp -all -inline -indices -- $re $line] {
            set path [string range $line {*}$f]
            if {[file pathtype $path] ne "absolute"} {set path [file join $R(proj) $path]}
            if {![file isfile $path]} {continue}
            set path [file normalize $path]
            set ln [string range $line {*}$n]
            set col [expr {[lindex $c 0] >= 0 ? [string range $line {*}$c] - 1 : 0}]
            set lt link[incr linkSeq]
            $con tag add link $l.[lindex $m 0] $l.[expr {[lindex $m 1] + 1}]
            $con tag add $lt $l.[lindex $m 0] $l.[expr {[lindex $m 1] + 1}]
            $con tag bind $lt <1> [list qc::openAt $path $ln [expr {max($col, 0)}]]
        }
        set i [$con index "$i +1 line"]
    }
    set R(scan) $i
}

proc qc::openAt {path line col} {
    if {$path ne $::qc::file} {
        openFile $path 1
        if {$::qc::file ne $path} {return}
    }
    gotoLine $line $col
}

proc qc::updateProjMenu {} {
    set m .mb.script.proj
    $m delete 0 end
    set pf [projectFile]
    if {$pf eq ""} {
        $m add command -label "(nenhum $::qc::projName encontrado)" -state disabled
        return
    }
    if {[catch {projectCmds $pf} cmds]} {
        $m add command -label "($::qc::projName inválido)" -state disabled
        return
    }
    set first 1
    dict for {name cmd} $cmds {
        $m add command -label "$name — $cmd" -command [list qc::runProject $pf $name] \
            -accelerator [expr {$first ? "Ctrl+Alt+R" : ""}]
        set first 0
    }
}

# Abre o .qconsole do projeto; se não existir, cria um modelo na pasta aberta
# no painel (ou na pasta do arquivo atual).
proc qc::editProjectFile {} {
    variable cfg
    variable file
    set pf [projectFile]
    if {$pf eq ""} {
        if {$cfg(folder) ne ""} {
            set root $cfg(folder)
        } elseif {$file ne ""} {
            set root [file dirname $file]
        } else {
            set root [chooseDir "Pasta do projeto" $cfg(lastdir)]
            if {$root eq ""} {return}
        }
        set pf [file join $root $::qc::projName]
        if {[file exists [file join $root build.sbt]]} {
            set cmds "run   {sbt run}\ntest  {sbt test}\nbuild {sbt compile}"
        } elseif {[file exists [file join $root Makefile]]} {
            set cmds "run   {make run}\nbuild {make}\ntest  {make test}"
        } else {
            set cmds "run   {echo \"defina o comando em $::qc::projName\"}"
        }
        writeFile $pf "# Comandos do projeto para o qconsole: uma linha por comando, nome {comando}.
# Ctrl+Alt+R executa o primeiro; os demais ficam em Executar > Comandos do projeto.
# Ctrl+R continua executando o arquivo atual e Ctrl+Shift+R a seleção.
# Os comandos rodam com sh -c nesta pasta. %F = arquivo aberto no editor,
# %R = esta pasta. Referências arquivo:linha:coluna na saída viram links.
$cmds
"
        if {$cfg(folder) ne ""} {refreshFolder}
    }
    openFile $pf
}

# ---------------------------------------------------------------------------
# Troca de linguagem e destaque de sintaxe
# ---------------------------------------------------------------------------

proc qc::setLang {id} {
    variable lang
    variable langs
    variable inited
    variable cfg
    set id [langAlias $id]
    if {$id ni $langs} {return}
    if {$id ni $inited} {
        lappend inited $id
        set h [hook init $id]
        if {$h ne ""} {
            if {[catch {$h} err]} {conAppend "Erro no init de $id: $err\n" stderr}
        }
    }
    set lang $id
    set ::qc::TB($::qc::ed,lang) $id
    set ::qc::langSel $id
    set ::qc::langName [lget name]
    set cfg(lang) $id
    compileLang
    updateTabs
    updateTemplateMenu
    updateFmtSaveMenu
    highlight
    updateTitle
    detectVersion
    # índice de biblioteca da linguagem (dica/F12), em segundo plano
    if {$cfg(hoverdef)} {apiStart $id}
    mdApply
}

# Monta a regex única da linguagem: cada token vira um grupo; um token com
# grupo interno colore só esse grupo.
proc qc::compileLang {} {
    variable H
    variable S
    variable ed
    variable TB
    set d [ldict]
    if {[info exists TB($ed,hltags)]} {
        foreach t $TB($ed,hltags) {catch {::qc::_edw tag delete $t}}
    }
    array unset H
    set parts {}
    set specs {}
    set g 1
    set tags {}
    foreach {tag re} [dict get $d tokens] {
        if {[catch {regexp -about -- $re} ab]} {
            conAppend "Regex inválida em [lget name] ($tag): $ab\n" stderr
            continue
        }
        set n [lindex $ab 0]
        lappend parts "($re)"
        lappend specs [list $tag $g [expr {$n > 0}]]
        incr g [expr {$n + 1}]
        if {$tag ne "word"} {lappend tags $tag}
    }
    set H(re) "(?w)[join $parts |]"
    set H(specs) $specs
    foreach sp $specs {
        lassign $sp st sg inner
        set H(spec,$sg) [list $st $inner]
    }
    set H(nfields) $g
    set wd [dict create]
    dict for {tag list} [dict get $d words] {
        foreach w $list {dict set wd $w $tag}
        lappend tags $tag
    }
    set H(words) $wd
    set H(defWords) [dict get $d defWords]
    set H(defTag) [dict get $d defTag]
    set H(capType) [dict get $d capType]
    set H(numRe) [dict get $d numberWord]
    set H(through) [dict get $d defThroughBrace]
    set H(pretty) [dict get $d pretty]
    set H(sub) [dict get $d sub]
    # TODO/FIXME/... nos comentários: da palavra até o fim da linha
    variable todoRe
    # (sem o fechamento de um comentário de bloco: */ |# *) -->)
    dict lappend H(sub) comment $todoRe todo \
        "${todoRe}(?:\[^\n*|-\]|\\*(?!\[/)\])|\\|(?!#)|-(?!->))*"
    set H(wordHook) [hook wordTag]
    # tokens com outra linguagem dentro (hook embed: CSS/JS no HTML...)
    set H(embed) [dict get $d embed]
    set H(embedHook) [expr {[llength $H(embed)] ? [hook embed] : ""}]
    # (tags de todas as linguagens: a de dentro pode ter estilos próprios)
    set langStyles {}
    if {$H(embedHook) ne ""} {
        foreach id $::qc::langs {
            set langStyles [dict merge $langStyles [lget styles $id]]
        }
        lappend tags {*}[dict keys [dict merge $S $langStyles]]
    }
    set H(rainbow) [expr {[dict get $d rainbow] ? [llength $::qc::rainbow] : 0}]
    # grupos do token string, se ele só vale no início de uma palavra
    set H(qws) {}
    if {[dict get $d quoteAtWordStart]} {
        foreach sp $specs {
            if {[lindex $sp 0] eq "string"} {lappend H(qws) [lindex $sp 1]}
        }
    }
    set subtags {}
    dict for {t rules} $H(sub) {
        foreach {cond st sre} $rules {lappend subtags $st}
    }
    lappend tags $H(defTag) number
    if {$H(capType) ne ""} {lappend tags $H(capType)}
    set rbStyles {}
    for {set k 0} {$k < $H(rainbow)} {incr k} {
        lappend tags rb$k
        dict set rbStyles rb$k [list [lindex $::qc::rainbow $k] {}]
    }
    if {$H(rainbow)} {
        lappend tags rbbad
        dict set rbStyles rbbad [list $::qc::C(stderr) B]
    }
    set tags [lsort -unique [concat $tags $subtags]]
    set H(tags) $tags
    set TB($ed,hltags) $tags
    set H(subtags) [lsort -unique $subtags]

    set styles [dict merge $S $rbStyles $langStyles [dict get $d styles]]
    # cores do tema para tags próprias das linguagens (tag, attr, key…)
    dict for {t v} $::qc::themeX {
        if {[dict exists $styles $t]} {dict set styles $t $v}
    }
    foreach t $tags {
        set opts {}
        if {[dict exists $styles $t]} {
            lassign [dict get $styles $t] color st
            if {$color ne ""} {lappend opts -foreground $color}
            switch -- $st {
                B {lappend opts -font QcMonoB}
                I {lappend opts -font QcMonoI}
                BI {lappend opts -font QcMonoBI}
            }
        }
        ::qc::_edw tag configure $t {*}$opts
    }
    foreach t [concat $H(subtags) unused warnline errline found bmatch bbad sel] {
        ::qc::_edw tag raise $t
    }
    ::qc::_edw tag lower curline
}

proc qc::schedHighlight {} {
    variable hlAfter
    after cancel $hlAfter
    set hlAfter [after 120 {qc::highlight inc}]
}

# Acumula o trecho alterado desde o último destaque: {primeira linha
# tocada, nº de linhas inalteradas no fim}. As duas medidas não mudam com
# edições feitas depois (acima ou abaixo), então dá para juntar com min.
proc qc::hlDirty {w first tail} {
    variable TB
    set f1 $first
    set t1 $tail
    if {[info exists TB($w,dirty)]} {
        lassign $TB($w,dirty) f0 t0
        set first [expr {min($f0, $first)}]
        set tail [expr {min($t0, $tail)}]
    }
    set TB($w,dirty) [list [expr {max(1, $first)}] [expr {max(0, $tail)}]]
    # índice de palavras do autocompletar
    if {[info exists TB($w,acre)]} {
        if {[info exists TB($w,acdirty)]} {
            lassign $TB($w,acdirty) f0 t0
            set f1 [expr {min($f0, $f1)}]
            set t1 [expr {min($t0, $t1)}]
        }
        set TB($w,acdirty) [list [expr {max(1, $f1)}] [expr {max(0, $t1)}]]
    }
    if {$w eq $::qc::ed} {acSched $w}
}

# Destaque de sintaxe. Os tokens vêm da regex H(re), aplicada em sequência
# (cada busca começa onde o token anterior terminou). Por linha ficam
# guardados (listas em TB):
#   <ed>,hlck  estado no começo da linha: "" se está dentro de um token
#              (comentário/string de várias linhas), "?" se não se sabe,
#              senão defNext (0/1)
#   <ed>,hlbr  rainbow: parênteses da linha {coluna caractere ...}
# (e as cores dos parênteses: ver qc::rainbowPass).
#
# mode:
#   full  (padrão) refaz tudo, em etapas (abrir arquivo, trocar linguagem)
#   inc   depois de edições registradas por hlDirty: recomeça na última
#         linha antes da edição com estado conhecido e para na primeira
#         linha do trecho inalterado do fim cujo estado coincide com o
#         anterior; dali em diante as tags (que o widget text desloca junto
#         com o texto) e os estados continuam valendo
#   sync  tudo de uma vez (testes)
# Cada etapa analisa no máximo umas 150 linhas além do necessário: se não
# convergir, grava o que fez e agenda a continuação (a interface não trava
# com uma aspa aberta num arquivo grande). A cor dos parênteses depende do
# arquivo todo e é refeita quando a análise termina.
proc qc::highlight {{mode full}} {
    variable ed
    variable H
    variable TB
    variable hlAfter
    after cancel $hlAfter
    set nl [lindex [split [$ed index end-1c] .] 0]
    set rb $H(rainbow)
    if {$mode eq "full"} {
        # estados desconhecidos: a análise incremental refaz tudo, em etapas
        set TB($ed,hlck) [lrepeat $nl ?]
        set TB($ed,hlsig) [hlSig]
        set TB($ed,hlbr) [lrepeat $nl {}]
        set TB($ed,hlrc) [lrepeat $nl {}]
        set TB($ed,hlstk) [lrepeat $nl ?]
        lset TB($ed,hlstk) 0 {}
        set TB($ed,hlcls) [lrepeat $nl ?]
        set TB($ed,rbp) [list 1 0 1]
        set TB($ed,dirty) [list 1 0]
        set mode inc
    }
    set inc [expr {$mode eq "inc"}]
    if {$inc && (![info exists TB($ed,dirty)] || ![info exists TB($ed,hlck)]
            || ![info exists TB($ed,hlsig)] || $TB($ed,hlsig) ne [hlSig])} {
        if {![info exists TB($ed,dirty)]} {return}
        # estados de outra linguagem/configuração: do zero
        tailcall highlight full
    }
    set sl 1 ;# linha onde a análise começa
    set ck {}
    set dl 0
    set firstTail [expr {$nl + 1}]
    if {$inc} {
        lassign $TB($ed,dirty) d0 tailN
        set ck $TB($ed,hlck)
        set dl [expr {$nl - [llength $ck]}]
        set sl [expr {max(1, min($d0 - 1, [llength $ck]))}]
        while {$sl > 1 && [lindex $ck $sl-1] in {"" ?}} {incr sl -1}
        # primeira linha do trecho final inalterado (só ali pode convergir)
        set firstTail [expr {max($nl - $tailN + 1, $sl + 1)}]
    }
    unset -nocomplain TB($ed,dirty)
    # Texto a partir da linha sl (offsets relativos a ela; ws: começo das
    # linhas já alcançadas, ns: começo da próxima, tlen+1 = não há), e só um
    # trecho dele: pegar o resto do widget custa caro. E = primeira linha
    # fora do trecho. Tokens de várias linhas cortados no fim do trecho
    # (regex com fechamento opcional) chegam até a borda e encerram a etapa
    # antes deles.
    if {!$inc} {
        set E [expr {$nl + 1}]
    } elseif {$firstTail - $sl > 150} {
        set E [expr {min($nl + 1, $sl + 150)}]
    } else {
        set E [expr {min($nl + 1, $firstTail + 60)}]
    }
    # um token que atravessa o fim do trecho: dobra o trecho e refaz (a
    # etapa precisa terminar fora de token para a próxima começar adiante)
    while 1 {
        set part [expr {$E <= $nl}]
        set txt [$ed get $sl.0 [expr {$part ? "$E.0" : "end-1c"}]]
        set tlen [string length $txt]
        set ws 0
        set ns [string first \n $txt]
        set ns [expr {$ns < 0 ? $tlen + 1 : $ns + 1}]
        set cl $sl ;# linha corrente (a de ws end)
        set cs 0 ;# ...e o começo dela
        set defNext [expr {$sl > 1 ? [lindex $ck $sl-1] : 0}]
        set newck [lrange $ck 0 $sl-2]
        lappend newck $defNext
        set L $sl ;# próxima linha (base 0) a receber estado
        set stop "" ;# conv: convergiu na linha L; part: fim do trecho
        set lbr {} ;# rainbow: parênteses da linha corrente
        set winbr {} ;# ...e das linhas analisadas
        foreach t $H(tags) {set rng($t) {}}
        set pretty [expr {$::qc::cfg(pretty) && [dict size $H(pretty)]}]
        set pw {} ;# palavras exibidas como símbolo
        set pe {} ;# ...e o trecho oculto de cada uma
        set qws [llength $H(qws)]
        set pos 0
        # etapa de trecho grande: todos os tokens dele de uma vez (mais
        # rápido). Trecho pequeno (digitação, converge logo) ou o texto todo
        # (cada aspa no meio de palavra refaria a busca até o fim): um por vez
        set bulk [expr {$part && $E - $sl > 100}]
        set nf $H(nfields)
        set mall {}
        set mi 0
        while 1 {
            if {$bulk} {
                if {$mi >= [llength $mall]} {
                    set mall [regexp -all -inline -indices -start $pos -- $H(re) $txt]
                    set mi 0
                }
                set m [lrange $mall $mi [expr {$mi + $nf - 1}]]
                incr mi $nf
            } else {
                set m [regexp -inline -indices -start $pos -- $H(re) $txt]
            }
            if {[llength $m]} {
                lassign [lindex $m 0] a z
            } else {
                set a [set z $tlen]
            }
            # estado no começo das linhas entre o token anterior e este
            while {$L < $nl && $ns <= $a} {
                if {$L + 1 >= $firstTail && [lindex $ck [expr {$L - $dl}]] eq $defNext} {
                    set stop conv
                    break
                }
                if {$part && $L + 2 >= $E} {
                    set stop part
                    break
                }
                if {$rb} {
                    lappend winbr $lbr
                    set lbr {}
                }
                lappend newck $defNext
                incr L
                set cl [expr {$sl + [llength $ws]}]
                set cs $ns
                lappend ws $ns
                set k [string first \n $txt $ns]
                set ns [expr {$k < 0 ? $tlen + 1 : $k + 1}]
            }
            if {$stop ne "" || ![llength $m]} {break}
            # aspas no meio de uma palavra (quoteAtWordStart): caractere comum
            if {$qws && $a > 0 && [string index $txt $a-1] ni {" " "\t" "\n" "\[" "\{" ";"}} {
                set mid 0
                foreach g $H(qws) {
                    if {[lindex $m $g 0] == $a} {set mid 1}
                }
                if {$mid} {
                    set pos [expr {$a + 1}]
                    set mall {}
                    continue
                }
            }
            if {$z >= $ns && $L < $nl} {
                # token de várias linhas: as linhas dentro dele ficam com ""
                set k $ns
                while {$k <= $z} {
                    if {$part && $L + 2 >= $E} {
                        set stop grow
                        break
                    }
                    if {$rb} {
                        lappend winbr $lbr
                        set lbr {}
                    }
                    lappend newck ""
                    incr L
                    lappend ws $k
                    set k [string first \n $txt $k]
                    set k [expr {$k < 0 ? $tlen + 1 : $k + 1}]
                    if {$L >= $nl} {break}
                }
                if {$stop ne ""} {break}
                set ns $k
                set cl [expr {$sl + [llength $ws] - 1}]
                set cs [lindex $ws end]
            }
            set pos [expr {$z >= $a ? $z + 1 : $a + 1}]
            # o primeiro grupo que casou (os grupos internos vêm depois do seu)
            set g [lsearch -exact -not -start 1 $m {-1 -1}]
            if {$g < 0 || ![info exists H(spec,$g)]} {continue}
            lassign $H(spec,$g) tag inner
            set r [lindex $m $g]
            if {$inner} {
                set r2 [lindex $m $g+1]
                if {[lindex $r2 0] >= 0} {set r $r2}
            }
            lassign $r a z
            if {$tag eq "word"} {
                set word [string range $txt $a $z]
                if {$pretty && [dict exists $H(pretty) $word]} {
                    lappend pw [hlIdx $ws $sl $ns $a] [hlIdx $ws $sl $ns [expr {$z + 1}]]
                    lappend pe [hlIdx $ws $sl $ns [expr {$a + 1}]] [hlIdx $ws $sl $ns [expr {$z + 1}]]
                }
                set tag ""
                set fromTable 0
                if {$H(numRe) ne "" && [regexp -- $H(numRe) $word]} {
                    set tag number
                } elseif {[dict exists $H(words) $word]} {
                    set tag [dict get $H(words) $word]
                    set fromTable 1
                }
                if {$H(wordHook) ne ""} {set tag [$H(wordHook) $word $tag $txt $a]}
                if {$tag ne ""} {
                    set defNext [expr {$fromTable && $word in $H(defWords)}]
                } elseif {$defNext} {
                    set tag $H(defTag)
                    set defNext 0
                } elseif {$H(capType) ne "" && [string is upper [string index $word 0]]} {
                    set tag $H(capType)
                } else {
                    set defNext 0
                    continue
                }
            } elseif {!($tag eq "brace" && $H(through))} {
                set defNext 0
            }
            if {$tag eq "brace" && $rb} {
                # a cor (nível de aninhamento) vem depois, em rainbowPass
                lappend lbr [expr {$a - $cs}] [string index $txt $a]
                continue
            }
            # índices: o token quase sempre está na linha corrente
            if {$a >= $cs && $z + 1 < $ns} {
                lappend rng($tag) $cl.[expr {$a - $cs}] $cl.[expr {$z + 1 - $cs}]
            } else {
                lappend rng($tag) [hlIdx $ws $sl $ns $a] [hlIdx $ws $sl $ns [expr {$z + 1}]]
            }
            # outra linguagem dentro do token: faixas {tag início fim} do hook
            if {$H(embedHook) ne "" && $tag in $H(embed)} {
                if {![catch {$H(embedHook) $tag [string range $txt $a $z]} ems]} {
                    foreach em $ems {
                        lassign $em et ia ie
                        if {![info exists rng($et)] || $ie <= $ia} {continue}
                        lappend rng($et) [hlIdx $ws $sl $ns [expr {$a + $ia}]] \
                            [hlIdx $ws $sl $ns [expr {$a + $ie}]]
                    }
                }
            }
            # sub-destaques (ex.: interpolação em strings)
            if {[dict exists $H(sub) $tag]} {
                set str [string range $txt $a $z]
                foreach {cond st sre} [dict get $H(sub) $tag] {
                    if {![regexp -- $cond $str]} {continue}
                    foreach sr [regexp -all -inline -indices -- $sre $str] {
                        lassign $sr ia iz
                        lappend rng($st) [hlIdx $ws $sl $ns [expr {$a + $ia}]] \
                            [hlIdx $ws $sl $ns [expr {$a + $iz + 1}]]
                    }
                }
            }
        }
        if {$stop ne "grow"} {break}
        set E [expr {min($nl + 1, $sl + 2 * ($E - $sl))}]
    }
    # newck tem os estados das linhas 0..L-1 (base 0)
    if {$rb} {lappend winbr $lbr}
    if {$stop eq ""} {
        # chegou ao fim do texto
        set to end
        set wend $nl
    } else {
        # linhas L.. (base 0): as do trecho final inalterado mantêm o estado
        # anterior; as que faltam analisar (etapa parcial) ficam "?", menos
        # a própria L, que começa fora de token: a próxima etapa começa nela
        set ft [expr {max($L, $firstTail - 1)}]
        if {$stop eq "part"} {
            lappend newck $defNext
            set ft [expr {max($ft, $L + 1)}]
            lappend newck {*}[lrepeat [expr {$ft - $L - 1}] ?]
        } else {
            lappend newck {*}[lrepeat [expr {$ft - $L}] ?]
        }
        lappend newck {*}[lrange $ck [expr {$ft - $dl}] end]
        set to [expr {$L + 1}].0
        set wend $L
    }
    set from $sl.0
    foreach t $H(tags) {
        if {$rb && [string match rb* $t]} {continue}
        ::qc::_edw tag remove $t $from $to
        if {[llength $rng($t)]} {::qc::_edw tag add $t {*}$rng($t)}
    }
    ::qc::_edw tag remove pword $from $to
    ::qc::_edw tag remove pel $from $to
    if {[llength $pw]} {
        ::qc::_edw tag add pword {*}$pw
        ::qc::_edw tag add pel {*}$pe
    }
    if {[llength $newck] == $nl} {
        set TB($ed,hlck) $newck
        set TB($ed,hlsig) [hlSig]
    } else {
        unset -nocomplain TB($ed,hlck)
    }
    set TB($ed,hlstat) [list $sl $wend $nl]
    if {$rb} {
        # parênteses por linha: os de antes e depois do trecho analisado
        # não mudaram (colunas relativas à linha)
        set rinc [expr {$inc && [info exists TB($ed,hlbr)] && [info exists TB($ed,hlstk)]}]
        set oldbr [expr {$rinc ? $TB($ed,hlbr) : {}}]
        set nb [lrange $winbr 0 [expr {$wend - $sl}]]
        if {$stop eq "part"} {
            set ft [expr {max($L + 1, $firstTail - 1)}]
            lappend nb {*}[lrepeat [expr {$ft - $L}] {}]
            set tailbr [lrange $oldbr [expr {$ft - $dl}] end]
        } elseif {$stop eq "conv"} {
            set tailbr [lrange $oldbr [expr {$L - $dl}] end]
        } else {
            set tailbr {}
        }
        set newbr [concat [lrange $oldbr 0 $sl-2] $nb $tailbr]
        # cores: só com a análise terminada. Etapas pendentes (rbp: {linha
        # inicial, linhas a mais, refazer até o fim}) juntam-se numa só
        if {[info exists TB($ed,rbp)]} {
            lassign $TB($ed,rbp) rf rdl rall
            set TB($ed,rbp) [list [expr {min($rf, $sl)}] [expr {$rdl + $dl}] 1]
        } else {
            set TB($ed,rbp) [list $sl $dl 0]
        }
        set TB($ed,hlbr) $newbr
        if {$stop ne "part"} {
            lassign $TB($ed,rbp) rf rdl rall
            unset TB($ed,rbp)
            if {!$rinc} {
                rainbowPass $newbr 0 1 $nl 0
            } elseif {$rall} {
                rainbowPass $newbr 1 $rf $nl $rdl
            } else {
                rainbowPass $newbr 1 $rf $wend $rdl
            }
        }
    }
    unset -nocomplain ::qc::TB($ed,praw)
    if {$stop eq "part"} {
        # continua depois de a interface respirar
        hlDirty $ed [expr {$L + 2}] [expr {$nl - max($L + 2, $firstTail) + 1}]
        set hlAfter [after 1 {qc::highlight inc}]
    } elseif {$inc} {
        schedFolds
    } else {
        computeFolds $txt
    }
    prettyCursor
    schedGutter
    if {$stop ne "part" && [winfo ismapped [fb]]} {markAll}
}

# Cor de cada parêntese pelo nível de aninhamento (rb0, rb1...); sem par, ou
# com o par trocado (ex.: "(]"): rbbad. br: por linha {coluna caractere ...}.
# Guarda por linha (TB): <ed>,hlrc as cores; <ed>,hlstk a pilha de aberturas
# pendentes no começo da linha ({linha índice fecho} ..., "?" = não
# conhecida) e <ed>,hlcls só os fechos dela.
#
# Incremental (inc 1; sl..wend = linhas reanalisadas, dl = linhas a mais):
# recomeça na última linha até sl com pilha conhecida (as aberturas antes
# de sl não mudaram de lugar) e para na primeira linha depois do trecho
# reanalisado em que a pilha tem os mesmos fechos que antes: dali em diante
# as cores não mudam. Se cada abertura ainda pendente terá par depois
# disso depende só dos fechos e do texto seguinte, então basta simular a
# pilha adiante até elas se resolverem. Só as linhas cuja cor mudou são
# retingidas. Depois do ponto de convergência os fechos guardados continuam
# valendo; as posições das aberturas, não ("?").
proc qc::rainbowPass {br inc sl wend dl} {
    variable ed
    variable H
    variable TB
    set n $H(rainbow)
    set nl [llength $br]
    set K 0
    set open {}
    set cls ""
    if {$inc} {
        set ostk $TB($ed,hlstk)
        set ocls $TB($ed,hlcls)
        set orc $TB($ed,hlrc)
        set K [expr {min($sl - 1, [llength $ostk] - 1)}]
        while {$K > 0 && [lindex $ostk $K] eq "?"} {incr K -1}
        set open [lindex $ostk $K]
        set cls [lindex $ocls $K]
        set rc [lrange $orc 0 $K-1]
    } else {
        set rc {}
    }
    set stk {}
    set sc {}
    set touched {} ;# linhas antes de K com cor mudada
    set conv -1
    for {set i $K} {$i < $nl} {incr i} {
        if {$inc && $i >= $wend && [lindex $ocls [expr {$i - $dl}]] eq $cls} {
            set conv $i
            break
        }
        lappend stk $open
        lappend sc $cls
        set cs {}
        set k 0 ;# índice do parêntese na linha
        foreach {col ch} [lindex $br $i] {
            set j [string first $ch "(\[\{"]
            if {$j >= 0} {
                set c [string index ")\]\}" $j]
                lappend open [list $i $k $c]
                append cls $c
                lappend cs ?
            } elseif {[llength $open] && [lindex $open end 2] eq $ch} {
                set t rb[expr {([llength $open] - 1) % $n}]
                lassign [lindex $open end] oi ok
                set open [lrange $open 0 end-1]
                set cls [string range $cls 0 end-1]
                if {$oi == $i} {
                    lset cs $ok $t
                } else {
                    if {[lindex $rc $oi $ok] ne $t} {
                        lset rc $oi $ok $t
                        if {$oi < $K} {lappend touched $oi}
                    }
                }
                lappend cs $t
            } else {
                lappend cs rbbad
            }
            incr k
        }
        lappend rc $cs
    }
    if {$conv >= 0} {
        # aberturas pendentes a partir de K: simula a pilha adiante até se
        # saber se cada uma tem par (nível j sai da pilha) ou não (fim)
        set lo [llength $open]
        set j 0
        foreach o $open {
            if {[lindex $o 0] >= $K} {
                set lo $j
                break
            }
            incr j
        }
        set got {} ;# níveis que encontraram par
        if {$lo < [llength $open]} {
            set sim [split $cls ""]
            for {set i $conv} {$i < $nl && [llength $sim] > $lo} {incr i} {
                foreach {col ch} [lindex $br $i] {
                    set jj [string first $ch "(\[\{"]
                    if {$jj >= 0} {
                        lappend sim [string index ")\]\}" $jj]
                    } elseif {[llength $sim] && [lindex $sim end] eq $ch} {
                        set sim [lrange $sim 0 end-1]
                        if {[llength $sim] < [llength $open]} {lappend got [llength $sim]}
                        if {[llength $sim] <= $lo} {break}
                    }
                }
            }
        }
        for {set j $lo} {$j < [llength $open]} {incr j} {
            lassign [lindex $open $j] oi ok
            lset rc $oi $ok [expr {$j in $got ? "rb[expr {$j % $n}]" : "rbbad"}]
        }
        lappend rc {*}[lrange $orc [expr {$conv - $dl}] end]
        set iend $conv
    } else {
        foreach o $open {
            lassign $o oi ok
            if {[lindex $rc $oi $ok] ne "rbbad"} {
                lset rc $oi $ok rbbad
                if {$oi < $K} {lappend touched $oi}
            }
        }
        set iend $nl
    }
    # linhas a retingir: as alteradas antes de K e, de K até iend, as que
    # mudaram de cor (as do trecho reanalisado sempre)
    set lines [lsort -integer -unique $touched]
    for {set i $K} {$i < $iend} {incr i} {
        set ln [expr {$i + 1}]
        if {!$inc || ($ln >= $sl && $ln <= $wend)} {
            lappend lines $i
        } else {
            set oi [expr {$i < $sl - 1 ? $i : $i - $dl}]
            if {[lindex $orc $oi] ne [lindex $rc $i]} {lappend lines $i}
        }
    }
    set rbtags [lmap t $H(tags) {if {[string match rb* $t]} {set t} else continue}]
    set adds {}
    set r0 -1
    set prev -2
    foreach i [concat $lines [list -9]] {
        # faixas contínuas para remover as tags antigas
        if {$i != $prev + 1} {
            if {$r0 >= 0} {
                foreach t $rbtags {::qc::_edw tag remove $t [expr {$r0 + 1}].0 "[expr {$prev + 1}].0 lineend"}
            }
            set r0 $i
        }
        set prev $i
        if {$i < 0} {break}
        set ln [expr {$i + 1}]
        foreach {col ch} [lindex $br $i] t [lindex $rc $i] {
            dict lappend adds $t $ln.$col $ln.[expr {$col + 1}]
        }
    }
    dict for {t r} $adds {::qc::_edw tag add $t {*}$r}
    # pilhas: conhecidas até iend; depois dele só os fechos (as aberturas
    # podem ter mudado de lugar)
    set nt [expr {$nl - $iend}]
    if {$inc} {
        set TB($ed,hlstk) [concat [lrange $ostk 0 $K-1] $stk [lrepeat $nt ?]]
        set TB($ed,hlcls) [concat [lrange $ocls 0 $K-1] $sc \
            [expr {$conv >= 0 ? [lrange $ocls [expr {$conv - $dl}] end] : {}}]]
    } else {
        set TB($ed,hlstk) $stk
        set TB($ed,hlcls) $sc
    }
    set TB($ed,hlbr) $br
    set TB($ed,hlrc) $rc
}

# offset (relativo à linha sl) -> índice do widget text; ws: começo das
# linhas já alcançadas, ns: começo da seguinte
proc qc::hlIdx {ws sl ns off} {
    if {$off >= $ns} {return [expr {$sl + [llength $ws]}].[expr {$off - $ns}]}
    set L [lsearch -bisect -integer $ws $off]
    return [expr {$sl + $L}].[expr {$off - [lindex $ws $L]}]
}

# O que invalida os estados guardados: linguagem e símbolos ligados.
proc qc::hlSig {} {
    return [list $::qc::lang $::qc::cfg(pretty) $::qc::H(re)]
}

# Blocos de recolher: no destaque incremental, só depois de uma pausa.
proc qc::schedFolds {} {
    variable foldAfter
    if {[info exists foldAfter]} {after cancel $foldAfter}
    set foldAfter [after 400 {
        unset -nocomplain ::qc::foldAfter
        qc::computeFolds [$::qc::ed get 1.0 end-1c]
        qc::schedGutter
    }]
}

# offset de caractere -> índice do widget text
proc qc::off2idx {starts off} {
    set L [lsearch -bisect -integer $starts $off]
    return [expr {$L + 1}].[expr {$off - [lindex $starts $L]}]
}

# ---------------------------------------------------------------------------
# Números de linha, cursor, pares de chaves
# ---------------------------------------------------------------------------

proc qc::edYscroll {w args} {
    if {![edVisible $w]} {return}
    [winfo parent $w].sy set {*}$args
    if {$w ne $::qc::ed} {
        otherGutter $w
        mdSync [winfo parent $w]
        return
    }
    schedGutter
    mdSync
    if {[llength $::qc::mcur]} {after idle {qc::drawCarets}}
    if {[llength [::qc::_edw tag ranges occ]] || [llength [::qc::_edw tag ranges sel]]} {occSched}
}

proc qc::edXscroll {w args} {
    if {![edVisible $w]} {return}
    [winfo parent $w].sx set {*}$args
    if {$w ne $::qc::ed} {otherGutter $w; return}
    schedGutter
    if {[llength $::qc::mcur]} {after idle {qc::drawCarets}}
}

# barras de rolagem -> editor exibido naquela janela
proc qc::hostScroll {host cmd args} {
    [hostEd $host] $cmd {*}$args
}

# Editor exibido numa janela (.pw.ed = principal; senão, janela desacoplada).
proc qc::hostEd {host} {
    if {$host eq ".pw.ed"} {return $::qc::dockCur}
    return $host.t
}

# O editor está à vista (aba da janela principal exibida ou desacoplada)?
proc qc::edVisible {w} {
    expr {[winfo parent $w] ne ".pw.ed" || $w eq $::qc::dockCur}
}

# Barra de busca da janela do editor ativo.
proc qc::fb {} {
    return [winfo parent $::qc::ed].find
}

# Números de linha de um editor visível que não é o ativo (ex.: rolado com
# a roda do mouse enquanto o foco está em outra janela).
proc qc::otherGutter {w} {
    if {![info exists ::qc::gutO($w)]} {
        set ::qc::gutO($w) 1
        # tclint-disable-next-line command-args
        after idle [list qc::drawGutter $w]
    }
}

proc qc::edConfigure {w} {
    if {$w eq $::qc::ed} {schedGutter} elseif {[winfo exists $w] && [edVisible $w]} {otherGutter $w}
}

proc qc::schedGutter {} {
    variable gutPending
    if {!$gutPending} {
        set gutPending 1
        after idle {qc::drawGutter}
    }
}

proc qc::drawGutter {{ed ""}} {
    variable C
    if {$ed eq ""} {
        variable gutPending 0
        set ed $::qc::ed
        # entre tirar um editor de cena e ativar outro
        if {$ed eq "" || ![winfo exists $ed]} {return}
        set main 1
    } else {
        unset -nocomplain ::qc::gutO($ed)
        if {![winfo exists $ed] || ![edVisible $ed]} {return}
        if {$ed eq $::qc::ed} {schedGutter; return}
        set main 0
        # símbolos e cursores extras ficariam fora do lugar
        foreach l [winfo children $ed] {place forget $l}
    }
    set gut [winfo parent $ed].gut
    $gut delete all
    set last [lindex [split [$ed index end-1c] .] 0]
    set digits [expr {max(3, [string length $last])}]
    # números | coluna dos marcadores de recolher/expandir
    set w [expr {[font measure QcMono [string repeat 9 $digits]] + 30}]
    if {[$gut cget -width] != $w} {$gut configure -width $w}
    set cur [lindex [split [$ed index insert] .] 0]
    set folds [expr {[info exists ::qc::TB($ed,folds)] ? $::qc::TB($ed,folds) : {}}]
    set folded [foldedHeads $ed]
    set hover [expr {[info exists ::qc::gutHover($gut)] && $::qc::gutHover($gut)}]
    set k [expr {max(3, [font metrics QcMono -linespace] * 3 / 10)}] ;# meio triângulo
    set mx [expr {$w - 10}]
    set dim [blend $C(gutfg) $C(gutbg) 0.55]
    set nl 0 ;# "⋯" dos blocos recolhidos
    set i [$ed index "@0,0 linestart"]
    if {[$ed dlineinfo $i] eq ""} {set i [$ed index "$i +1 line"]}
    set hasFolds [llength [foldTags $ed]]
    lassign [gitMarks $ed] gl gd
    set first 1
    while {[$ed compare $i < end]} {
        # linhas de um bloco recolhido: pula para depois dele
        set e [expr {$hasFolds ? [foldEndAt $ed $i] : ""}]
        if {$e ne "" && [$ed compare $e > $i]} {
            set i $e
            continue
        }
        set d [$ed dlineinfo $i]
        if {$d eq ""} {break}
        set n [lindex [split $i .] 0]
        $gut create text [expr {$w - 22}] [lindex $d 1] -anchor ne -text $n \
            -font QcMono -fill [expr {$n == $cur ? $C(gutcur) : $C(gutfg)}]
        if {[dict size $gl] || [dict size $gd]} {
            gitDrawLine $gut $w $n [lindex $d 1] [lindex $d 3] $gl $gd $first
        }
        set first 0
        set my [expr {[lindex $d 1] + [lindex $d 3] / 2}]
        if {[dict exists $folded $n]} {
            $gut create polygon [expr {$mx - $k / 2}] [expr {$my - $k}] \
                [expr {$mx + $k / 2 + 1}] $my [expr {$mx - $k / 2}] [expr {$my + $k}] \
                -fill $C(gutcur) -outline $C(gutcur)
            set bb [$ed bbox "$n.0 lineend"]
            if {$bb ne ""} {
                set l $ed.fd$nl
                if {![winfo exists $l]} {
                    label $l -text "⋯" -font QcMono -padx 4 -pady 0 -bd 0 \
                        -highlightthickness 0 -cursor hand2 \
                        -foreground $C(gutcur) -background $C(uiactive)
                    bindtags $l [list $l QcFoldMark QcPretty]
                }
                set ::qc::fdLine($l) $n
                place $l -x [expr {[lindex $bb 0] + 6}] -y [lindex $bb 1] \
                    -height [lindex $bb 3] -bordermode outside
                incr nl
            }
        } elseif {$hover && [dict exists $folds $n]} {
            $gut create polygon [expr {$mx - $k}] [expr {$my - $k / 2}] \
                [expr {$mx + $k}] [expr {$my - $k / 2}] $mx [expr {$my + $k / 2 + 1}] \
                -fill $dim -outline $dim
        }
        set i [$ed index "$i +1 line"]
    }
    while {[winfo exists $ed.fd$nl]} {
        place forget $ed.fd$nl
        incr nl
    }
    drawRulers $ed
    lazyIndentGuides $ed
    if {$main} {drawPretty}
}

# As guias de indentação são frames sobre o texto: mover um deles faz o
# widget redesenhar as linhas por baixo, o que triplica o custo de cada
# passo da rolagem. Enquanto a primeira linha visível muda (rolagem), elas
# ficam escondidas e voltam quando a vista para.
proc qc::lazyIndentGuides {ed} {
    variable TB
    set top [$ed index @0,0]
    set moved [expr {[info exists TB($ed,igtop)] && $TB($ed,igtop) ne $top}]
    set TB($ed,igtop) $top
    if {[info exists TB($ed,igafter)]} {after cancel $TB($ed,igafter)}
    if {$moved && $::qc::cfg(indentguides)} {
        set n 0
        while {[winfo exists $ed.ig$n]} {
            place forget $ed.ig$n
            incr n
        }
        # tclint-disable-next-line command-args
        set TB($ed,igafter) [after 120 [list qc::lazyIndentGuidesDone $ed]]
        return
    }
    unset -nocomplain TB($ed,igafter)
    drawIndentGuides $ed
}

proc qc::lazyIndentGuidesDone {ed} {
    unset -nocomplain ::qc::TB($ed,igafter)
    if {[winfo exists $ed] && [edVisible $ed]} {drawIndentGuides $ed}
}

# --- guias de coluna (cfg(rulers)) -----------------------------------------
# Linhas verticais finas sobre o editor, redesenhadas junto com a margem
# (rolagem, zoom, redimensionamento). A posição vem do x da linha exibida no
# topo (negativo quando rolado na horizontal) + coluna * largura do caractere.
proc qc::drawRulers {ed} {
    variable cfg
    set i 0
    if {$cfg(rulerson) && [set d [$ed dlineinfo @0,0]] ne ""} {
        set x0 [lindex $d 0]
        set cw [font measure QcMono 0]
        set left [expr {[$ed cget -padx] + [$ed cget -bd]}]
        set wd [winfo width $ed]
        foreach c $cfg(rulers) {
            if {![string is integer -strict $c] || $c < 1} {continue}
            set x [expr {$x0 + $c * $cw}]
            if {$x < $left || $x >= $wd} {continue}
            set l $ed.rl$i
            if {![winfo exists $l]} {
                frame $l -width 1 -bd 0 -highlightthickness 0 -cursor xterm \
                    -background $::qc::C(ruler)
                bindtags $l [list $l QcRuler QcPretty]
            }
            set mapped [winfo manager $l]
            place $l -x $x -y 0 -width 1 -relheight 1
            # abaixo dos símbolos, cursores extras e marcadores de bloco
            if {$mapped eq ""} {lower $l}
            incr i
        }
    }
    while {[winfo exists $ed.rl$i]} {
        place forget $ed.rl$i
        incr i
    }
}

# --- guias de indentação (cfg(indentguides)) ------------------------------
# Uma linha vertical em cada nível de indentação (colunas 0, n, 2n... com n =
# "indent" da linguagem) nas linhas indentadas além dele. Linhas em branco
# valem como a menor indentação entre a linha não vazia anterior e a
# seguinte, para a guia não se partir no meio do bloco. Trechos seguidos do
# mesmo nível viram um só frame.
proc qc::lineIndent {s tw} {
    if {[string is space $s]} {return -1}
    set lead [string range $s 0 [expr {[string length $s] \
        - [string length [string trimleft $s " \t"]] - 1}]]
    if {[string first \t $lead] < 0} {return [string length $lead]}
    set ind 0
    foreach c [split $lead ""] {
        set ind [expr {$c eq "\t" ? ($ind / $tw + 1) * $tw : $ind + 1}]
    }
    return $ind
}

proc qc::drawIndentGuides {ed} {
    variable cfg
    set n 0
    if {$cfg(indentguides)} {
        set id [expr {[info exists ::qc::TB($ed,lang)] ? $::qc::TB($ed,lang) : ""}]
        # na abertura o editor pode ser desenhado antes de ter linguagem
        if {[catch {lget indent $id} tw] || ![string is integer -strict $tw] || $tw < 1} {
            set tw 4
        }
        # linhas visíveis: {indentação yTopo yBase}
        set rows {}
        set x0 ""
        set bot [$ed index "@0,[winfo height $ed]"]
        set i [$ed index "@0,0 linestart"]
        # sem blocos recolhidos nem quebra de linha, cada linha é uma
        # dlineinfo só e não precisa de foldEndAt
        set hasFolds [llength [foldTags $ed]]
        set wrap [expr {[$ed cget -wrap] ne "none"}]
        while {[$ed compare $i <= $bot]} {
            set e [expr {$hasFolds ? [foldEndAt $ed $i] : ""}]
            if {$e ne "" && [$ed compare $e > $i]} {
                set i [$ed index "$e linestart"]
                if {[$ed compare $e != "$e linestart"]} {set i [$ed index "$i +1 line"]}
                continue
            }
            set d [$ed dlineinfo $i]
            if {$d eq "" && ![llength $rows]} {set d [$ed dlineinfo @0,0]}
            if {$d ne ""} {
                if {$x0 eq ""} {set x0 [lindex $d 0]}
                set y [lindex $d 1]
                set dl [expr {$wrap ? [$ed dlineinfo "$i lineend"] : $d}]
                if {$dl eq ""} {set dl $d}
                set yb [expr {[lindex $dl 1] + [lindex $dl 3]}]
                set lastN [lindex [split $i .] 0]
                lappend rows [list [lineIndent [$ed get $i "$i lineend"] $tw] $y $yb $lastN]
            }
            set nx [$ed index "$i +1 line"]
            if {[$ed compare $nx == $i] || [$ed compare $nx >= end]} {break}
            set i $nx
        }
        if {[llength $rows] && $x0 ne ""} {
            # linhas em branco: menor indentação entre a anterior e a seguinte
            # (procurando fora da área visível, até 200 linhas)
            set first [lindex [split [$ed index "@0,0 linestart"] .] 0]
            set last [lindex [split [$ed index "end-1c"] .] 0]
            set prev 0
            for {set k [expr {$first - 1}]} {$k >= max(1, $first - 200)} {incr k -1} {
                set v [lineIndent [$ed get $k.0 "$k.0 lineend"] $tw]
                if {$v >= 0} {set prev $v; break}
            }
            set lastVis [expr {$lastN + 1}]
            set next 0
            for {set k $lastVis} {$k <= min($last, $lastVis + 200)} {incr k} {
                set v [lineIndent [$ed get $k.0 "$k.0 lineend"] $tw]
                if {$v >= 0} {set next $v; break}
            }
            set nr [llength $rows]
            set after [lrepeat $nr $next]
            for {set k [expr {$nr - 1}]} {$k >= 0} {incr k -1} {
                lset after $k $next
                set v [lindex $rows $k 0]
                if {$v >= 0} {set next $v}
            }
            set ind {}
            set maxi 0
            set k 0
            foreach r $rows {
                set v [lindex $r 0]
                if {$v < 0} {
                    set v [expr {min($prev, [lindex $after $k])}]
                } else {
                    set prev $v
                }
                lappend ind $v
                set maxi [expr {max($maxi, $v)}]
                incr k
            }
            lassign [activeIndentGuide $ed $tw $last] ac ba bb
            set cw [font measure QcMono 0]
            set left [expr {[$ed cget -padx] + [$ed cget -bd]}]
            set wd [winfo width $ed]
            for {set c 0} {$c < $maxi} {incr c $tw} {
                set x [expr {$x0 + $c * $cw}]
                if {$x < $left} {continue}
                if {$x >= $wd} {break}
                set y0 ""
                foreach r [concat $rows {{}}] v [concat $ind -1] {
                    if {$v > $c} {
                        if {$y0 eq ""} {
                            set y0 [lindex $r 1]
                            set la [lindex $r 3]
                        }
                        set y1 [lindex $r 2]
                        set lb [lindex $r 3]
                        continue
                    }
                    if {$y0 ne ""} {
                        set act [expr {$c == $ac && $la <= $bb && $lb >= $ba}]
                        indentGuide $ed $n $x $y0 $y1 $act
                        incr n
                        set y0 ""
                    }
                }
            }
        }
    }
    while {[winfo exists $ed.ig$n]} {
        place forget $ed.ig$n
        incr n
    }
}

# Guia do bloco onde está o cursor: {coluna primeira última}, com as linhas
# do corpo do bloco inteiro (também fora da área visível, para a guia
# continuar acesa ao rolar). Na linha que abre um bloco (a seguinte é mais
# indentada) é a guia do corpo dele; nas outras, a do nível mais interno
# que passa pela linha. Coluna -1: nenhuma.
proc qc::activeIndentGuide {ed tw last} {
    # só depende do cursor e do texto: guardado até um dos dois mudar (ao
    # rolar, as guias são redesenhadas a cada passo; ver qc::edProxy)
    set key [list [$ed index insert] $tw $last]
    if {[info exists ::qc::TB($ed,igact)] && [lindex $::qc::TB($ed,igact) 0] eq $key} {
        return [lindex $::qc::TB($ed,igact) 1]
    }
    set r [activeIndentGuideCalc $ed $tw $last]
    set ::qc::TB($ed,igact) [list $key $r]
    return $r
}

proc qc::activeIndentGuideCalc {ed tw last} {
    lassign [activeIndentCol $ed $tw $last] ac head cl
    if {$ac < 0} {return {-1 0 0}}
    # linhas não vazias com indentação <= ac delimitam o bloco
    set sp [expr {min($ac, 255)}]
    set nt [expr {min($ac / $tw, 255)}]
    set pat "^(?:\[ \]{0,$sp}|\t{0,$nt})\\S"
    if {$head} {
        set a [expr {$cl + 1}]
    } else {
        set h [$ed search -backwards -regexp -- $pat $cl.0 1.0]
        set a [expr {$h eq "" ? 1 : [lindex [split $h .] 0] + 1}]
    }
    set b $last
    if {$cl < $last} {
        set e [$ed search -regexp -- $pat [expr {$cl + 1}].0 end]
        if {$e ne "" && [$ed compare $e > $cl.0]} {set b [expr {[lindex [split $e .] 0] - 1}]}
    }
    return [list $ac $a $b]
}

# {coluna éCabeçalho linhaDoCursor} da guia ativa (coluna -1: nenhuma).
proc qc::activeIndentCol {ed tw last} {
    set cl [lindex [split [$ed index insert] .] 0]
    set ci [lineIndent [$ed get $cl.0 "$cl.0 lineend"] $tw]
    set ni -1
    set nl $cl
    for {set k [expr {$cl + 1}]} {$k <= min($last, $cl + 200)} {incr k} {
        set v [lineIndent [$ed get $k.0 "$k.0 lineend"] $tw]
        if {$v >= 0} {
            set ni $v
            set nl $k
            break
        }
    }
    if {$ci < 0} {
        # linha em branco: vale a menor entre a anterior e a seguinte
        set pi 0
        for {set k [expr {$cl - 1}]} {$k >= max(1, $cl - 200)} {incr k -1} {
            set v [lineIndent [$ed get $k.0 "$k.0 lineend"] $tw]
            if {$v >= 0} {set pi $v; break}
        }
        set ci [expr {min($pi, max($ni, 0))}]
    } elseif {$ni > $ci} {
        return [list [expr {$ci / $tw * $tw}] 1 $cl]
    }
    if {$ci <= 0} {return [list -1 0 $cl]}
    return [list [expr {($ci - 1) / $tw * $tw}] 0 $cl]
}

proc qc::indentGuide {ed n x y0 y1 {act 0}} {
    set l $ed.ig$n
    if {![winfo exists $l]} {
        frame $l -width 1 -bd 0 -highlightthickness 0 -cursor xterm
        bindtags $l [list $l QcRuler QcPretty]
    }
    # mexer só no que mudou: reconfigurar e reempilhar janelas a cada passo
    # da rolagem custa mais que o resto do desenho
    set bg $::qc::C([expr {$act ? "indguideact" : "indguide"}])
    if {[$l cget -background] ne $bg} {$l configure -background $bg}
    set mapped [winfo manager $l]
    place $l -x $x -y $y0 -width 1 -height [expr {max(1, $y1 - $y0)}]
    if {$mapped eq ""} {lower $l}
}

# clique sobre a guia: cursor no ponto do editor logo abaixo
bind QcRuler <1> {
    set ed [winfo parent %W]
    $ed mark set insert @[expr {[winfo x %W] + %x}],[expr {[winfo y %W] + %y}]
    $ed tag remove sel 1.0 end
    focus $ed
    break
}

proc qc::applyRulers {} {
    foreach w $::qc::tabs {
        if {![winfo exists $w] || ![edVisible $w]} {continue}
        if {$w eq $::qc::ed} {schedGutter} else {otherGutter $w}
    }
}

proc qc::rulersDialog {} {
    set w .rulercfg
    if {[winfo exists $w]} {raise $w; focus $w.f.e; return}
    toplevel $w -background $::qc::C(ui)
    wm title $w "Guias de coluna"
    wm transient $w .
    ttk::frame $w.f -padding 10
    ttk::label $w.f.l -text "Colunas (separadas por espaço; vazio = nenhuma):"
    ttk::entry $w.f.e -width 30 -textvariable ::qc::rulerTmp
    ttk::label $w.f.h -style Status.TLabel -text "ex.: 80 120"
    ttk::frame $w.f.b
    ttk::button $w.f.b.ok -text OK -command qc::rulersDialogApply
    ttk::button $w.f.b.no -text Cancelar -command [list destroy $w]
    pack $w.f.b.no $w.f.b.ok -side right -padx {6 0}
    pack $w.f -fill both -expand 1
    pack $w.f.l -anchor w
    pack $w.f.e -fill x -pady 4
    pack $w.f.h -anchor w
    pack $w.f.b -fill x -pady {8 0}
    bind $w <Return> qc::rulersDialogApply
    bind $w <Escape> [list destroy $w]
    set ::qc::rulerTmp $::qc::cfg(rulers)
    wm geometry $w +[expr {[winfo rootx .] + 200}]+[expr {[winfo rooty .] + 120}]
    focus $w.f.e
    $w.f.e selection range 0 end
}

proc qc::rulersDialogApply {} {
    variable cfg
    set cols {}
    foreach c [regexp -all -inline {[^\s,;]+} $::qc::rulerTmp] {
        if {![string is integer -strict $c] || $c < 1} {
            set ::qc::status "Coluna inválida: $c"
            bell
            return
        }
        lappend cols [expr {$c}]
    }
    destroy .rulercfg
    set cfg(rulers) [lsort -integer -unique $cols]
    if {[llength $cfg(rulers)]} {set cfg(rulerson) 1}
    applyRulers
}

proc qc::gutterClick {x y} {
    variable ed
    set i [$ed index "@0,$y linestart"]
    # coluna dos marcadores: recolhe/expande o bloco
    set g [winfo parent $ed].gut
    if {[set h [gitHunkAt $g $x $y]] ne ""} {
        gitPopShow $ed $h
        return
    }
    if {$x >= [winfo width $g] - 20} {
        set n [lindex [split $i .] 0]
        if {[dict exists [foldedHeads] $n] || ([info exists ::qc::TB($ed,folds)]
                && [dict exists $::qc::TB($ed,folds) $n])} {
            foldToggle $n
            focus $ed
            return
        }
    }
    $ed mark set insert $i
    $ed tag remove sel 1.0 end
    $ed tag add sel $i "$i +1 line"
    focus $ed
}

# --- recolher/expandir blocos --------------------------------------------
# Os blocos vêm da indentação: uma linha seguida de linhas mais indentadas
# (as em branco não contam) abre um bloco que vai até a última delas. Em
# Markdown, cada título também abre um, até o próximo de nível igual ou
# maior. TB(<editor>,folds) = dict linha do cabeçalho -> última linha.
# Um bloco recolhido é uma tag "fold:N" (-elide 1) do começo da linha
# seguinte ao cabeçalho ao começo da linha seguinte à última: o cabeçalho
# continua visível (com "⋯" no fim). Cada bloco tem a sua tag, então os
# internos continuam recolhidos quando o externo é expandido.

proc qc::computeFolds {txt} {
    variable ed
    set tw [lget indent]
    if {![string is integer -strict $tw] || $tw < 1} {set tw 4}
    set md [expr {$::qc::lang eq "markdown"}]
    set folds [dict create]
    set stack {} ;# {linha indentação} dos cabeçalhos abertos
    set heads {} ;# Markdown: {linha nível} dos títulos abertos
    set fence 0
    set last 0 ;# última linha não vazia
    set n 0
    foreach ln [split $txt \n] {
        incr n
        if {$md} {
            if {[regexp {^ {0,3}(```|~~~)} $ln]} {
                set fence [expr {!$fence}]
            } elseif {!$fence && [regexp {^ {0,3}(#{1,6})(?:[ \t]|$)} $ln -> h]} {
                set lv [string length $h]
                while {[llength $heads] && [lindex $heads end 1] >= $lv} {
                    set s [lindex $heads end 0]
                    if {$last > $s} {dict set folds $s $last}
                    set heads [lrange $heads 0 end-1]
                }
                lappend heads [list $n $lv]
            }
        }
        if {[string is space $ln]} {continue}
        set lead [string range $ln 0 [expr {[string length $ln] \
            - [string length [string trimleft $ln " \t"]] - 1}]]
        if {[string first \t $lead] < 0} {
            set ind [string length $lead]
        } else {
            set ind 0
            foreach c [split $lead ""] {
                set ind [expr {$c eq "\t" ? ($ind / $tw + 1) * $tw : $ind + 1}]
            }
        }
        while {[llength $stack] && [lindex $stack end 1] >= $ind} {
            set s [lindex $stack end 0]
            if {$last > $s && ![dict exists $folds $s]} {dict set folds $s $last}
            set stack [lrange $stack 0 end-1]
        }
        lappend stack [list $n $ind]
        set last $n
    }
    foreach e [concat $stack $heads] {
        set s [lindex $e 0]
        if {$last > $s && ![dict exists $folds $s]} {dict set folds $s $last}
    }
    set ::qc::TB($ed,folds) $folds
    # blocos recolhidos que a edição desmanchou (não começam/terminam mais
    # num começo de linha) voltam a aparecer
    foreach t [foldTags] {
        set r [::qc::_edw tag ranges $t]
        lassign $r a b
        if {[llength $r] != 2 || ![string match *.0 $a] || [::qc::_edw compare $a < 2.0]
            || (![string match *.0 $b] && [::qc::_edw compare $b < end-1c])} {
            ::qc::_edw tag delete $t
        }
    }
}

proc qc::foldTags {{w ::qc::_edw}} {
    lsearch -all -inline -glob [$w tag names] fold:*
}

# Cabeçalhos recolhidos: dict linha -> tags
proc qc::foldedHeads {{w ::qc::_edw}} {
    set d [dict create]
    foreach t [foldTags $w] {
        foreach {a b} [$w tag ranges $t] {
            dict lappend d [expr {[lindex [split $a .] 0] - 1}] $t
        }
    }
    return $d
}

# Fim (exclusive) do trecho recolhido que contém idx ("" se nenhum).
proc qc::foldEndAt {w idx} {
    set end ""
    foreach t [$w tag names $idx] {
        if {![string match fold:* $t]} {continue}
        set b [lindex [$w tag prevrange $t "$idx +1c"] 1]
        if {$b ne "" && ($end eq "" || [$w compare $b > $end])} {set end $b}
    }
    return $end
}

proc qc::foldLine {n} {
    variable ed
    if {![info exists ::qc::TB($ed,folds)] || ![dict exists $::qc::TB($ed,folds) $n]} {return 0}
    if {[dict exists [foldedHeads] $n]} {return 0}
    set e [dict get $::qc::TB($ed,folds) $n]
    set t fold:[incr ::qc::foldSeq]
    ::qc::_edw tag configure $t -elide 1
    ::qc::_edw tag add $t [expr {$n + 1}].0 [expr {$e + 1}].0
    return 1
}

proc qc::unfoldLine {n} {
    set d [foldedHeads]
    if {![dict exists $d $n]} {return 0}
    foreach t [dict get $d $n] {::qc::_edw tag delete $t}
    return 1
}

# Cursor escondido num bloco recolhido: vai para o fim do cabeçalho.
proc qc::foldFixCaret {} {
    variable ed
    while {[set e [foldEndAt ::qc::_edw insert]] ne ""} {
        set a ""
        foreach t [::qc::_edw tag names insert] {
            if {![string match fold:* $t]} {continue}
            set s [lindex [::qc::_edw tag prevrange $t "insert +1c"] 0]
            if {$a eq "" || [::qc::_edw compare $s < $a]} {set a $s}
        }
        $ed mark set insert "$a -1c"
    }
}

proc qc::foldToggle {n} {
    if {![unfoldLine $n] && [foldLine $n]} {foldFixCaret}
    schedGutter
}

# Ctrl+Shift+[: recolhe o bloco mais interno que contém o cursor.
proc qc::foldCursor {} {
    variable ed
    set c [lindex [split [$ed index insert] .] 0]
    if {![info exists ::qc::TB($ed,folds)]} {return}
    set done [foldedHeads]
    set best 0
    dict for {s e} $::qc::TB($ed,folds) {
        if {$s <= $c && $c <= $e && $s > $best && ![dict exists $done $s]} {set best $s}
    }
    if {$best && [foldLine $best]} {
        foldFixCaret
        $ed see insert
        schedGutter
    }
}

# Ctrl+Shift+]: expande o bloco recolhido na linha do cursor.
proc qc::unfoldCursor {} {
    variable ed
    if {[unfoldLine [lindex [split [$ed index insert] .] 0]]} {schedGutter}
}

proc qc::foldAll {} {
    variable ed
    if {![info exists ::qc::TB($ed,folds)]} {return}
    foreach s [dict keys $::qc::TB($ed,folds)] {foldLine $s}
    foldFixCaret
    $ed see insert
    schedGutter
}

proc qc::unfoldAll {} {
    foreach t [foldTags] {::qc::_edw tag delete $t}
    schedGutter
}

# Expande os blocos recolhidos que escondem idx (ex.: o cursor foi para
# dentro de um com Ir para linha ou Localizar).
proc qc::foldReveal {{idx insert}} {
    set hit 0
    foreach t [::qc::_edw tag names $idx] {
        if {[string match fold:* $t]} {
            ::qc::_edw tag delete $t
            set hit 1
        }
    }
    if {$hit} {schedGutter}
    return $hit
}

# Clique no "⋯" de um bloco recolhido: expande.
proc qc::foldMarkClick {l} {
    if {![info exists ::qc::fdLine($l)]} {return}
    set e [winfo parent $l]
    activateTab $e
    unfoldLine $::qc::fdLine($l)
    schedGutter
}

bind QcFoldMark <1> {qc::foldMarkClick %W; break}

# Mouse sobre a margem: mostra os marcadores dos blocos que podem ser
# recolhidos (os recolhidos aparecem sempre).
proc qc::gutHover {g on} {
    set ::qc::gutHover($g) $on
    set e [hostEd [winfo parent $g]]
    if {$e eq $::qc::ed} {schedGutter} elseif {$e ne "" && [winfo exists $e]} {otherGutter $e}
}

proc qc::onChange {} {
    ::qc::_edw tag remove errline 1.0 end
    ::qc::_edw tag remove warnline 1.0 end
    qc::clearLineMsgs
    schedHighlight
    mdSched
    schedGutter
    unusedSched
    gitSched $::qc::ed
    onCursor
}

proc qc::onCursor {} {
    variable curPending
    if {!$curPending} {
        set curPending 1
        after idle {qc::updateCursor}
    }
}

proc qc::updateCursor {} {
    variable ed
    variable curPending 0
    # entre tirar um editor de cena e ativar outro
    if {$ed eq "" || ![winfo exists $ed]} {return}
    # cursor dentro de um bloco recolhido (Ir para linha, Localizar…): expande
    if {[foldReveal]} {$ed see insert}
    lassign [split [$ed index insert] .] l c
    set ::qc::lncol "Ln $l, Col [expr {$c + 1}]"
    set nsel 0
    foreach {a b} [$ed tag ranges sel] {incr nsel [$ed count -chars $a $b]}
    if {$nsel > 0} {append ::qc::lncol " ($nsel selecionados)"}
    ::qc::_edw tag remove curline 1.0 end
    ::qc::_edw tag add curline "insert linestart" "insert lineend +1c"
    matchBrackets
    prettyCursor
    schedGutter
    drawCarets
    syncAnchor
    occHighlight
}

# Shift+setas e Shift+clique estendem a seleção a partir da âncora do Tk,
# que só muda num clique: depois de mover o cursor pelo teclado (Home,
# setas, Ctrl+G…) ou de uma seleção feita pelo nosso código (Shift+Home,
# Ctrl+D, Localizar…), a seleção partia do lugar do último clique e perdia
# o começo. Fora de um arrasto do mouse, a âncora fica no cursor (sem
# seleção) ou na ponta da seleção oposta a ele.
proc qc::syncAnchor {} {
    variable ed
    variable btnDown
    if {$btnDown} {return}
    set name [expr {[info commands ::tk::TextAnchor] ne "" ? [tk::TextAnchor $ed] : "anchor"}]
    if {![llength [::qc::_edw tag ranges sel]]} {
        set a insert
    } else {
        set a [expr {[::qc::_edw compare insert == sel.first] ? "sel.last" : "sel.first"}]
    }
    ::qc::_edw mark set $name $a
}

# Palavra selecionada: destaca as outras ocorrências dela (palavra inteira)
# na parte visível do editor; refeito ao rolar (ver qc::edYscroll).
proc qc::occSched {} {
    variable occPending
    if {!$occPending} {
        set occPending 1
        after idle {qc::occHighlight}
    }
}

proc qc::occHighlight {} {
    variable ed
    variable occPending 0
    if {![winfo exists $ed]} {return}
    ::qc::_edw tag remove occ 1.0 end
    set r [::qc::_edw tag ranges sel]
    if {[llength $r] != 2} {return}
    lassign $r a b
    if {[lindex [split $a .] 0] != [lindex [split $b .] 0]} {return}
    set w [::qc::_edw get $a $b]
    if {![regexp {^\w+$} $w]} {return}
    set top [::qc::_edw index "@0,0 linestart"]
    set bot [::qc::_edw index "@0,[winfo height $ed] lineend"]
    set lens {}
    set hits [::qc::_edw search -all -regexp -count lens -- "\\m$w\\M" $top $bot]
    foreach i $hits n $lens {
        if {$i ne $a} {::qc::_edw tag add occ $i "$i +${n}c"}
    }
}

# --- símbolos no lugar de palavras (chave "pretty" da linguagem) -----------
# A palavra continua no texto: o 1º caractere fica sob um label com o símbolo
# e o resto recebe a tag pel (oculta). A palavra sob o cursor aparece como é,
# para poder ser editada.
proc qc::prettyCursor {} {
    variable ed
    variable TB
    if {[info exists TB($ed,praw)]} {
        set s $TB($ed,praw)
        unset TB($ed,praw)
        set r [::qc::_edw tag nextrange pword $s]
        if {$r ne "" && [::qc::_edw compare [lindex $r 0] == $s]} {
            ::qc::_edw tag add pel "$s +1c" [lindex $r 1]
        }
    }
    set r [::qc::_edw tag prevrange pword "insert +1c"]
    if {$r ne "" && [::qc::_edw compare insert <= [lindex $r 1]]} {
        ::qc::_edw tag remove pel {*}$r
        set TB($ed,praw) [lindex $r 0]
    }
}

proc qc::drawPretty {} {
    variable ed
    variable H
    variable C
    set i 0
    if {[info exists H(pretty)] && [dict size $H(pretty)]} {
        set p [::qc::_edw index @0,0]
        set bot [::qc::_edw index "@0,[winfo height $ed] lineend"]
        while {[set r [::qc::_edw tag nextrange pword $p $bot]] ne ""} {
            lassign $r s e
            set p $e
            if {"pel" ni [::qc::_edw tag names "$s +1c"]} {continue}
            set word [::qc::_edw get $s $e]
            set bb [::qc::_edw bbox $s]
            if {$bb eq "" || ![dict exists $H(pretty) $word]} {continue}
            lassign $bb x y w h
            # cores e fonte das tags do caractere (em ordem de prioridade)
            set fg $C(edfg)
            set bg $C(edbg)
            set font QcMono
            foreach t [::qc::_edw tag names $s] {
                if {$t eq "sel"} {
                    set bg $C(sel)
                    continue
                }
                set v [::qc::_edw tag cget $t -foreground]
                if {$v ne ""} {set fg $v}
                set v [::qc::_edw tag cget $t -background]
                if {$v ne ""} {set bg $v}
                set v [::qc::_edw tag cget $t -font]
                if {$v ne ""} {set font $v}
            }
            set l $ed.pl$i
            if {![winfo exists $l]} {
                label $l -padx 0 -pady 0 -bd 0 -highlightthickness 0 -cursor xterm
                bindtags $l [list $l QcPretty]
            }
            $l configure -text [dict get $H(pretty) $word] -foreground $fg \
                -background $bg -font $font
            set ::qc::plIdx($l) $s
            place $l -x $x -y $y -width $w -height $h -bordermode outside
            incr i
        }
    }
    while {[winfo exists $ed.pl$i]} {
        place forget $ed.pl$i
        incr i
    }
}

# Clique no símbolo: cursor no começo da palavra (que então aparece).
proc qc::prettyClick {l} {
    set ed [winfo parent $l]
    if {![info exists ::qc::plIdx($l)]} {return}
    $ed mark set insert $::qc::plIdx($l)
    $ed tag remove sel 1.0 end
    focus $ed
}

# a roda do mouse sobre o símbolo rola o editor
bind QcPretty <1> {qc::prettyClick %W}
foreach ev {MouseWheel Shift-MouseWheel} {
    bind QcPretty <$ev> [string map [list EV $ev] {
        event generate [winfo parent %W] <EV> -delta %D \
            -x [expr {[winfo x %W] + %x}] -y [expr {[winfo y %W] + %y}]
    }]
}
foreach ev {Button-4 Button-5 Shift-Button-4 Shift-Button-5} {
    catch {
        bind QcPretty <$ev> [string map [list EV $ev] {
            event generate [winfo parent %W] <EV> \
                -x [expr {[winfo x %W] + %x}] -y [expr {[winfo y %W] + %y}]
        }]
    }
}

# Verdadeiro se a posição está dentro de string/comentário (pelo destaque).
proc qc::inLiteral {idx} {
    foreach t [::qc::_edw tag names $idx] {
        if {$t in {string comment directive}} {return 1}
    }
    return 0
}

proc qc::matchBrackets {} {
    variable ed
    ::qc::_edw tag remove bmatch 1.0 end
    ::qc::_edw tag remove bbad 1.0 end
    set pairs {\{ \} \[ \] ( )}
    set i ""
    foreach cand {"insert -1c" insert} {
        set ch [$ed get $cand]
        if {$ch in $pairs && [$ed compare $cand < end-1c]} {
            set i [$ed index $cand]
            break
        }
    }
    if {$i eq "" || [inLiteral $i]} {return}
    set k [lsearch -exact $pairs $ch]
    if {$k % 2 == 0} {
        set open $ch; set close [lindex $pairs $k+1]; set fwd 1
    } else {
        set open [lindex $pairs $k-1]; set close $ch; set fwd 0
    }
    set re "\[\\$open\\$close\]"
    set depth 1
    set pos $i
    for {set n 0} {$n < 20000} {incr n} {
        if {$fwd} {
            set pos [::qc::_edw search -forwards -regexp -- $re "$pos +1c" end]
        } else {
            set pos [::qc::_edw search -backwards -regexp -- $re $pos 1.0]
        }
        if {$pos eq ""} {break}
        if {[inLiteral $pos]} {continue}
        if {[$ed get $pos] eq $ch} {incr depth} else {incr depth -1}
        if {$depth == 0} {
            ::qc::_edw tag add bmatch $i "$i +1c" $pos "$pos +1c"
            return
        }
    }
    ::qc::_edw tag add bbad $i "$i +1c"
}

# Posição do "(" / "[" / "{" ainda aberto que envolve idx ("" se nenhum).
proc qc::enclosingOpen {idx} {
    set depth 0
    set pos [::qc::_edw index $idx]
    for {set n 0} {$n < 20000} {incr n} {
        set pos [::qc::_edw search -backwards -regexp -- {[][(){}]} $pos 1.0]
        if {$pos eq ""} {break}
        if {[inLiteral $pos]} {continue}
        if {[::qc::_edw get $pos] in {) \] \}}} {
            incr depth
        } elseif {$depth == 0} {
            return $pos
        } else {
            incr depth -1
        }
    }
    return ""
}

# ---------------------------------------------------------------------------
# Comandos de edição
# ---------------------------------------------------------------------------

# Executa várias alterações como um único passo de desfazer (aninhável).
proc qc::atomic {script} {
    variable atomicDepth
    set ed $::qc::ed
    if {[incr atomicDepth] == 1} {
        $ed edit separator
        $ed configure -autoseparators 0
    }
    try {
        uplevel 1 $script
    } finally {
        if {[incr atomicDepth -1] == 0} {
            $ed configure -autoseparators 1
            $ed edit separator
        }
    }
}

proc qc::editCmd {what} {
    catch {$::qc::ed edit $what}
    $::qc::ed see insert
}

proc qc::selectAll {w} {
    switch -- [winfo class $w] {
        Text {
            $w tag add sel 1.0 end-1c
            $w mark set insert end-1c
        }
        TEntry - Entry {
            $w selection range 0 end
            $w icursor end
        }
    }
}

proc qc::paste {w} {
    variable mpart
    if {[catch {clipboard get} data]} {return}
    if {$w eq $::qc::ed && [llength $::qc::mcur] && !$::qc::mapplying} {
        # uma linha por cursor (ex.: copiado de uma seleção em bloco): cada
        # cursor recebe a sua, na ordem do texto; senão, tudo em cada um
        set lines [split $data \n]
        set ids [multiOrder]
        if {[llength $lines] == [llength $ids]} {
            array unset mpart
            foreach id $ids l $lines {set mpart($id) $l}
            multiApply qc::pastePart
        } else {
            multiApply [list qc::paste $w]
        }
        return
    }
    atomic {
        catch {$w delete sel.first sel.last}
        $w insert insert $data
    }
    $w see insert
}

# Parte do texto colado que cabe ao cursor em edição (ver qc::paste).
proc qc::pastePart {} {
    variable mpart
    variable ed
    set data [expr {[info exists mpart($::qc::mid)] ? $mpart($::qc::mid) : ""}]
    catch {$ed delete sel.first sel.last}
    $ed insert insert $data
}

proc qc::selLines {} {
    variable ed
    if {[llength [$ed tag ranges sel]]} {
        set a [lindex [split [$ed index sel.first] .] 0]
        set z [$ed index sel.last]
        lassign [split $z .] zl zc
        if {$zc == 0 && $zl > $a} {incr zl -1}
        return [list $a $zl]
    }
    set l [lindex [split [$ed index insert] .] 0]
    return [list $l $l]
}

proc qc::indentStr {} {
    if {[lget useTabs]} {return \t}
    return [string repeat " " [lget indent]]
}

proc qc::indent {in} {
    variable ed
    set hasSel [llength [$ed tag ranges sel]]
    lassign [selLines] a z
    set ind [indentStr]
    set iw [lget indent]
    if {$in && (!$hasSel || $a == $z && [$ed get sel.first sel.last] ne [$ed get $a.0 "$a.0 lineend"])} {
        catch {$ed delete sel.first sel.last}
        $ed insert insert $ind
        $ed see insert
        return
    }
    atomic {
        for {set l $a} {$l <= $z} {incr l} {
            if {$in} {
                if {[$ed get $l.0 "$l.0 lineend"] ne ""} { $ed insert $l.0 $ind }
            } else {
                set lead [$ed get $l.0 $l.$iw]
                regexp "^( {1,$iw}|\t)?" $lead -> ws
                if {$ws ne ""} { $ed delete $l.0 "$l.0 +[string length $ws]c" }
            }
        }
    }
    if {$hasSel} {
        $ed tag remove sel 1.0 end
        $ed tag add sel $a.0 "$z.0 lineend +1c"
    }
}

# Enter com auto-indentação: hook newlineIndent da linguagem ou, por padrão,
# mais um nível quando a linha termina com algo que casa com indentAfter.
proc qc::newline {} {
    variable ed
    catch {$ed delete sel.first sel.last}
    # Enter no fim de um cabeçalho recolhido expande o bloco
    foldReveal "insert +1c"
    set h [hook newlineIndent]
    if {$h ne ""} {
        # o hook pode tratar o Enter sozinho (return -code break)
        if {[catch {$h} ind] == 3} {
            $ed see insert
            return
        }
        $ed insert insert "\n$ind"
        $ed see insert
        return
    }
    set before [$ed get "insert linestart" insert]
    regexp {^[ \t]*} $before ws
    set code $before
    if {[lget commentRe] ne ""} {set code [regsub -- [lget commentRe] $code ""]}
    set extra ""
    if {[regexp -- [lget indentAfter] $code]} {set extra [indentStr]}
    set open [string index [string trimright $code] end]
    set next [$ed get insert]
    if {$extra ne "" && "$open$next" in {\{\} () \[\]}} {
        $ed insert insert "\n$ws$extra"
        set m [$ed index insert]
        $ed insert insert "\n$ws"
        $ed mark set insert $m
    } else {
        $ed insert insert "\n$ws$extra"
    }
    $ed see insert
}

proc qc::closeChar {ch} {
    variable ed
    catch {$ed delete sel.first sel.last}
    set before [$ed get "insert linestart" insert]
    # linha só com espaços: desindenta um nível antes de fechar o bloco
    if {[string first $ch [lget dedentChars]] >= 0 && [regexp {^[ \t]+$} $before]} {
        set iw [lget indent]
        if {[string index $before end] eq "\t"} {
            set n 1
        } else {
            set n [expr {[string length $before] % $iw}]
            if {$n == 0} {set n $iw}
        }
        $ed delete "insert -${n}c" insert
    }
    $ed insert insert $ch
    $ed see insert
}

proc qc::duplicateLine {} {
    variable ed
    lassign [selLines] a z
    set chunk [$ed get $a.0 "$z.0 lineend"]
    $ed insert "$z.0 lineend" "\n$chunk"
    $ed mark set insert "insert +[expr {$z - $a + 1}] lines"
    $ed see insert
}

# Ctrl+Shift+U / Ctrl+U: maiúsculas/minúsculas (how = toupper/tolower) na
# seleção, ou na palavra do cursor sem seleção; mantém cursor e seleção.
# Com vários cursores, vale para cada um.
proc qc::changeCase {how} {
    variable ed
    if {[llength $::qc::mcur] && !$::qc::mapplying} {
        multiApply [list qc::changeCase $how]
        return
    }
    if {[llength [$ed tag ranges sel]]} {
        set a [$ed index sel.first]
        set z [$ed index sel.last]
    } elseif {[llength [set w [wordAt insert]]]} {
        lassign $w - a z
    } else {
        return
    }
    set old [$ed get $a $z]
    set new [string $how $old]
    if {$new eq $old} return
    set ins [$ed index insert]
    set hadSel [llength [$ed tag ranges sel]]
    atomic {
        $ed replace $a $z $new
    }
    # o tamanho não muda (salvo raras letras Unicode), então os índices valem
    $ed mark set insert $ins
    if {$hadSel} {$ed tag add sel $a "$a +[string length $new]c"}
    $ed see insert
}

# Ctrl+Shift+↑/↓: move a linha atual (ou as da seleção) uma linha para
# cima/baixo, mantendo cursor e seleção; um único passo de desfazer.
proc qc::moveLines {d} {
    variable ed
    lassign [selLines] a z
    set last [lindex [split [$ed index end-1c] .] 0]
    if {($d < 0 && $a <= 1) || ($d > 0 && $z >= $last)} return
    set sel [$ed tag ranges sel]
    set ins [$ed index insert]
    atomic {
        if {$d < 0} {
            set o [expr {$a - 1}]
            set other [$ed get $o.0 "$o.0 lineend"]
            $ed delete $o.0 $a.0
            $ed insert "[expr {$z - 1}].0 lineend" "\n$other"
        } else {
            set o [expr {$z + 1}]
            set other [$ed get $o.0 "$o.0 lineend"]
            $ed delete "$z.0 lineend" "$o.0 lineend"
            $ed insert $a.0 "$other\n"
        }
    }
    set shift {{i d} {
        lassign [split $i .] l c
        return [expr {$l + $d}].$c
    }}
    $ed tag remove sel 1.0 end
    if {[llength $sel] == 2} {
        $ed tag add sel [apply $shift [lindex $sel 0] $d] [apply $shift [lindex $sel 1] $d]
    }
    $ed mark set insert [apply $shift $ins $d]
    $ed see insert
}

# ---------------------------------------------------------------------------
# Fechamento automático de pares
# ---------------------------------------------------------------------------

# Abre/fecha dos pares da linguagem corrente: {aberturas fechamentos}.
proc qc::pairLists {} {
    set o {}; set c {}
    foreach p [lget autoPairs] {
        lappend o [string index $p 0]
        lappend c [string index $p 1]
    }
    return [list $o $c]
}

# <KeyPress> do editor: trata os caracteres de pares; 1 = tratado.
proc qc::keyChar {ch state} {
    if {$state & 0x0C || [string length $ch] != 1} {return 0} ;# Ctrl / Alt
    lassign [pairLists] o c
    if {$ch ni $o && $ch ni $c && $ch ni {) ] \}}} {return 0}
    typeChar $ch
    if {$ch eq "\}"} {blockFormat}
    return 1
}

# Digita um caractere no cursor, com a lógica de pares:
#  - abertura com seleção: envolve a seleção (que continua selecionada);
#  - abertura sem seleção: insere o par e deixa o cursor no meio, se o
#    próximo caractere for espaço, fim de linha ou fechamento;
#  - fechamento igual ao próximo caractere: só passa por cima dele.
proc qc::typeChar {ch} {
    variable ed
    lassign [pairLists] opens closes
    set hasSel [llength [::qc::_edw tag ranges sel]]
    set prev [expr {[$ed compare insert == 1.0] ? "" : [$ed get "insert -1c"]}]
    set next [$ed get insert]
    set k [lsearch -exact $opens $ch]
    if {$k >= 0} {
        set cl [lindex $closes $k]
        if {$hasSel} {
            set a [$ed index sel.first]
            set b [$ed index sel.last]
            atomic {
                $ed insert $b $cl
                $ed insert $a $ch
            }
            ::qc::_edw tag remove sel 1.0 end
            ::qc::_edw tag add sel "$a +1c" "$b +1c"
            $ed mark set insert "$b +1c"
            $ed see insert
            return
        }
        if {$ch eq $cl && $next eq $ch && $prev ne "\\"} {
            $ed mark set insert "insert +1c"
            return
        }
        set ok [expr {
            $next eq "" || [string is space $next] || $next in $closes
            || $next in {, ; : .}
        }]
        if {$ok && $ch eq $cl} {
            # aspas: não depois de letra/dígito (ex.: don't) nem de "\"
            set ok [expr {![regexp {[\w\\]} $prev] && $prev ne $ch}]
        }
        if {$ok} {
            $ed insert insert $ch$cl
            $ed mark set insert "insert -1c"
        } else {
            $ed insert insert $ch
        }
        $ed see insert
        return
    }
    if {!$hasSel && $next eq $ch && $ch in $closes} {
        $ed mark set insert "insert +1c"
        return
    }
    if {$ch in {) ] \}}} {
        closeChar $ch
        return
    }
    catch {$ed delete sel.first sel.last}
    $ed insert insert $ch
    $ed see insert
}

# ---------------------------------------------------------------------------
# Formatar o bloco ao fechar a chave
# ---------------------------------------------------------------------------
# Ao digitar "}", o bloco que ela fecha é reindentado (e só ele), nas
# linguagens com a chave closeFormat: "indent" (recuo e espaços no fim da
# linha) ou "c" (também o espaçamento de if(...){ e }else{). É feito aqui
# mesmo, sem ferramenta externa, para não atrasar a digitação.
#
# O plugin GroovySublime tem as mesmas regras em Python (groovy_indent.py): o
# que mudar aqui para o Groovy tem que mudar lá também.

# Strings, comentários e chaves (o resto não interessa). Um "/regex/" só é
# reconhecido depois de = ~ ( , :, que pode ser uma chave a contar.
proc qc::bfRegex {id} {
    set com [expr {$id eq "css" ? "" : {//[^\n]*|}}]
    set raw [expr {$id eq "go" ? {`[^`]*`?} : {`(?:[^`\\]|\\.)*`?}}]
    set tri [expr {$id ne "groovy" ? "" : {"""(?:[^"\\]|\\.|"(?!""))*(?:""")?|'''(?:[^'\\]|\\.|'(?!''))*(?:''')?|\$/(?:[^/$]|\$[/$]|\$(?![/$])|/(?!\$))*(?:/\$)?|}}]
    set rx [expr {$id ni {groovy javascript} ? "" : {[=~(,:][ \t]*/(?![/*])(?:[^/\\\n]|\\.)+/|}}]
    return "$com/\\*(?:\[^*\]|\\*(?!/))*(?:\\*/)?|$tri$rx\"(?:\[^\"\\\\\\n\]|\\\\.)*\"?|'(?:\[^'\\\\\\n\]|\\\\.)*'?|$raw|\[\]\[(){}\]"
}

# Largura do recuo (tab = um nível).
proc qc::bfWidth {line unit} {
    regexp {^[ \t]*} $line ws
    return [string length [string map [list \t [string repeat " " $unit]] $ws]]
}

# Recuo que o arquivo usa: a diferença mais comum entre uma linha terminada
# em "{" e a seguinte; def se não der para saber.
proc qc::bfUnit {lines def} {
    set n [dict create]
    set prev ""
    foreach l $lines {
        if {[string trim $l] eq ""} {continue}
        if {[string index [string trimright $prev] end] eq "\{" && [string index [string trimleft $l] 0] ne "\}"} {
            set d [expr {[bfWidth $l $def] - [bfWidth $prev $def]}]
            if {$d in {2 3 4 8}} {dict incr n $d}
        }
        set prev $l
    }
    set best $def
    set max [expr {[dict exists $n $def] ? [dict get $n $def] : 1}]
    dict for {d c} $n {
        if {$c > $max} {set best $d; set max $c}
    }
    return $best
}

# text termina na "}" digitada (o que vem depois dela na linha está em tail).
# Retorna {primeira linha (base 0) {linhas novas}}, ou "" se não há o que fazer.
proc qc::bfFormat {id text tail unit tabs spacing {base ""}} {
    # 1. pilha de chaves até a que fecha
    set end [expr {[string length $text] - 1}]
    set stack {}
    set lits {}
    set open -1
    foreach m [regexp -all -inline -indices -- [bfRegex $id] $text] {
        lassign $m a z
        set ch [string index $text $a]
        if {$z > $a} {
            if {$ch eq "("} {lappend stack ( $a}
            # o caractere antes de /regex/ não é parte dela
            lappend lits [expr {$ch in {= ~ ( , :} ? $a + 1 : $a}] $z
            if {$z >= $end} {return ""}
            continue
        }
        if {$ch in {( [ \{}} {
            lappend stack $ch $a
        } elseif {$ch in {) \] \}}} {
            if {![llength $stack]} {return ""}
            if {[lindex $stack end-1] ne [string map {) ( \] [ \} \{} $ch]} {return ""}
            set o [lindex $stack end]
            if {$a == $end} {set open $o}
            set stack [lrange $stack 0 end-2]
            # par que começou numa linha anterior: from(<fim>) = início
            if {[string first \n [string range $text $o $a]] >= 0} {set from($a) $o}
        }
    }
    if {$open < 0} {return ""}
    set s0 [expr {[string last \n $text $open] + 1}]
    if {[string first \n $text $open] < 0} {return ""}
    set first [regexp -all \n [string range $text 0 $s0-1]]

    # recuo da instrução que abre o bloco: ela pode ter começado antes da
    # linha da chave, numa condição quebrada em várias linhas
    set b0 $s0
    while 1 {
        set to $b0
        foreach c [array names from] {
            if {$c >= $b0 && $c < $open && $from($c) < $to} {
                set to [expr {[string last \n $text $from($c)] + 1}]
            }
        }
        if {$to == $b0 && $b0 > 0} {
            set q [expr {[string last \n $text $b0-2] + 1}]
            if {[regexp {(?:&&|\|\|)[ \t]*$} [string range $text $q $b0-2]]} {set to $q}
        }
        if {$to >= $b0} {break}
        set b0 $to
    }
    set base0 [expr {$base ne "" ? $base : [bfWidth [string range $text $b0 $s0+200] $unit]}]

    # 2. o bloco com strings (\x01) e comentários (espaço) mascarados; as
    # linhas que começam dentro deles: inside(<linha>) = s | c<linha inicial>
    set block [string range $text $s0 end]
    set mask ""
    set p 0
    foreach {a z} $lits {
        if {$a < $s0} {continue}
        set a [expr {$a - $s0}]
        set z [expr {$z - $s0}]
        set lit [string range $block $a $z]
        set isCom [regexp {^/[/*]} $lit]
        append mask [string range $block $p $a-1] \
            [regsub -all {[^\n]} $lit [expr {$isCom ? " " : "\x01"}]]
        set nl [regexp -all \n $lit]
        if {$nl} {
            set l0 [regexp -all \n [string range $block 0 $a]]
            for {set k 1} {$k <= $nl} {incr k} {
                set inside([expr {$l0 + $k}]) [expr {$isCom ? "c$l0" : "s"}]
            }
            # SQL: o texto também é alinhado, {linha inicial, menor recuo}
            if {$id eq "groovy" && [set min [bfSql $lit $unit]] >= 0} {
                for {set k 1} {$k <= $nl} {incr k} {
                    set sql([expr {$l0 + $k}]) [list $l0 $min [expr {$k == $nl}]]
                }
            }
        }
        set p [expr {$z + 1}]
    }
    append mask [string range $block $p end]
    set raw [split $block \n]
    set msk [split $mask \n]

    # 3. recuo de cada linha. Pilha: {recuo novo e antigo da linha que abriu,
    # conteúdo alinhado?, switch?, já teve case?}
    set st {}
    set out {}
    set i -1
    set prev ""
    set stmt {0 0} ;# {novo antigo} da última linha que não é continuação
    set extra 0 ;# corpo sem chaves de if/for/while/else
    foreach r $raw m $msk {
        incr i
        set old [bfWidth $r $unit]
        set body [string trimleft $r " \t"]
        set mt [string trim $m]
        set cut 0
        set asis 0
        set lbase "" ;# recuo {novo antigo} de quem abre chaves nesta linha
        if {$i == 0} {
            set lbase [list $base0 $base0]
            set ind $old
            set stmt [list $ind $old]
        } elseif {[info exists inside($i)]} {
            if {[info exists sql($i)] && [string trim $body] ne ""} {
                lassign $sql($i) l0 min last
                set ind [expr {$last ? $news($l0) : $news($l0) + $unit + $old - $min}]
            } elseif {$inside($i) eq "s"} {
                set asis 1
                set ind $old
            } else {
                set l0 [string range $inside($i) 1 end]
                set ind [expr {max(0, $old + $news($l0) - $olds($l0))}]
            }
        } elseif {[string trim $body] eq ""} {
            lappend out ""
            continue
        } else {
            regexp {^[\]\)\}\s]*} $mt lead
            set cut [regexp -all {[\]\)\}]} $lead]
            set isCase 0
            if {$cut} {
                for {set k 0} {$k < $cut && [llength $st]} {incr k} {
                    set top [lindex $st end]
                    set st [lrange $st 0 end-1]
                }
                set ind [bfKeep $id $top $old $unit 0]
                set extra 0
                # .a { } seguido de .b: continua a instrução do começo
                set stmt [lindex $top 6]
            } else {
                set top [lindex $st end]
                lassign $top base obase aligned sw case
                set ind [bfKeep $id $top $old $unit 1]
                set isCase [expr {$sw ne "" && $sw && [regexp {^(?:case\M.*|default\s*)(?::|->)} $mt]}]
                set cont [expr {!$isCase && $mt ne "" && $prev ne "" && [bfCont $id $prev $mt [lindex $top 5]]}]
                if {$aligned} {
                    set ind [expr {max(0, $base + $old - $obase)}]
                } elseif {$mt eq "" && $old == $obase} {
                    # comentário na coluna de quem abriu o bloco: fica nela
                    set ind $base
                } elseif {$cont} {
                    lassign $stmt sn so
                    set d [expr {$old - $so}]
                    set ind [expr {$sn + ($d > 0 ? $d
                        : $id eq "css" || [string index $prev 0] in {) \] \}} ? 0 : $unit)}]
                    # condição em várias linhas: o corpo segue a instrução
                    if {![string match .* $mt] && $id ne "css"} {set lbase $stmt}
                } elseif {$isCase} {
                    # "case" na coluna do switch também é um estilo: vale o
                    # do primeiro (no Go é sempre assim)
                    if {!$case} {set case [expr {$id eq "go" || $old <= $obase ? 2 : 1}]}
                    if {$case == 2} {set ind $base}
                    lset st end 4 $case
                    set extra 0
                } else {
                    if {$case == 1} {incr ind $unit}
                    if {$extra && [string index $mt 0] ne "\{"} {incr ind $extra}
                }
                if {!$cont && $mt ne ""} {set stmt [list $ind $old]}
            }
            # diretivas do C ficam onde estão
            if {$id eq "c" && [string index $body 0] eq "#"} {set asis 1}
        }
        set news($i) $ind
        set olds($i) $old

        # chaves da linha (as do começo já saíram da pilha)
        if {$lbase eq ""} {set lbase [list $ind $old]}
        set n 0
        foreach b [regexp -all -inline -indices {[][(){}]} $m] {
            set x [lindex $b 0]
            set ch [string index $m $x]
            if {$ch in {) \] \}}} {
                if {[incr n] > $cut} {
                    if {[llength $st]} {
                        set lbase [lrange [lindex $st end] 0 1]
                        set stmt [lindex $st end 6]
                    }
                    set st [lrange $st 0 end-1]
                }
                continue
            }
            set rest [string trim [string range $m $x+1 end]]
            set al [expr {$rest ne "" && ![regexp {^[^\{\}()]*->$} $rest]}]
            set isSw [expr {$ch eq "\{" && [regexp {\mswitch\M} $m]}]
            # conteúdo alinhado: a referência é a própria linha
            lassign $lbase bn bo
            if {$al} {lassign [list $ind $old] bn bo}
            lappend st [list $bn $bo $al $isSw 0 $ch $stmt]
        }
        if {$mt ne ""} {
            set prev $mt
            if {$id in {groovy c javascript} && [bfHeader $mt]} {
                incr extra $unit
            } else {
                set extra 0
            }
        }

        if {$asis} {
            lappend out $r
            continue
        }
        if {$spacing eq "c"} {
            set body [bfSpacing $body [string range $m end-[expr {[string length $body] - 1}] end]]
        }
        # espaços no fim da linha, menos os de uma string que continua
        if {![info exists inside([expr {$i + 1}])] || $inside([expr {$i + 1}]) ne "s"} {
            if {$i < [llength $raw] - 1} {set body [string trimright $body " \t"]}
        }
        if {$body eq ""} {
            lappend out ""
        } elseif {$i == 0} {
            regexp {^[ \t]*} $r ws
            lappend out $ws$body
        } elseif {$tabs} {
            lappend out [string repeat \t [expr {$ind / $unit}]][string repeat " " [expr {$ind % $unit}]]$body
        } else {
            lappend out [string repeat " " $ind]$body
        }
    }
    return [list $first $out]
}

# Reindenta o texto inteiro, como se fosse o conteúdo de um bloco de recuo
# negativo; sem mudança se as chaves não fecham.
proc qc::bfAll {id text {spacing indent}} {
    set lines [split $text \n]
    set unit [lget indent $id]
    set nt [llength [lsearch -all -glob $lines "\t*"]]
    set tabs [expr {$nt > 0 && $nt > [llength [lsearch -all -glob $lines " *"]]}]
    set r [bfFormat $id "\{\n$text\n\}" "" $unit $tabs $spacing -$unit]
    if {$r eq "" || [lindex $r 0] != 0} {return $text}
    set new [join [lrange [lindex $r 1] 1 end-1] \n]
    # só espaços podem ter mudado
    if {[regsub -all {[ \t]} $new ""] ne [regsub -all {[ \t]} $text ""]} {return $text}
    return $new
}

# String de aspas triplas só com SQL (ou HQL), em que o recuo não faz
# diferença: o menor recuo do texto; -1 = outra coisa, não mexer.
proc qc::bfSql {lit unit} {
    set q [string range $lit 0 2]
    if {$q ni [list \'\'\' \"\"\"] || [string length $lit] < 6 || [string range $lit end-2 end] ne $q} {return -1}
    set lines [split [string range $lit 3 end-3] \n]
    # o texto começa e termina em linhas próprias
    if {[string trim [lindex $lines 0]] ne "" || [string trim [lindex $lines end]] ne ""} {return -1}
    set txt [string trim [join $lines \n]]
    if {![regexp -nocase {^(?:select\s.*\sfrom\s|insert\s+into\s|update\s+\S+\s.*\mset\s|delete\s+from\s|with\s+\w+\s+as\s*\(|from\s+[\w.]+\s+(?:as\s+)?\w+\s)} "$txt "]} {return -1}
    set min -1
    foreach l $lines {
        # texto SQL entre aspas que passa de uma linha para outra: não mexer
        foreach c {' \" `} {
            if {([string length $l] - [string length [string map [list $c ""] $l]]) % 2} {return -1}
        }
        if {[string index $l end] eq "\\"} {return -1}
        if {[string trim $l] eq ""} {continue}
        set w [bfWidth $l $unit]
        if {$min < 0 || $w < $min} {set min $w}
    }
    return $min
}

# Recuo dentro (level 1) ou no fechamento (0) do bloco top. Em ( ) e [ ],
# um recuo maior, mas de níveis inteiros, é escolha de quem escreveu: fica.
proc qc::bfKeep {id top old unit level} {
    lassign $top base obase
    set d [expr {$old - $obase}]
    if {[lindex $top 5] ne "\{" && $id ne "json" && $d > $level * $unit && $d <= 2 * $unit && $d % $unit == 0} {
        return [expr {$base + $d}]
    }
    return [expr {$base + $level * $unit}]
}

# Só o cabeçalho de um if/for/while (ou else), com o corpo na linha seguinte?
proc qc::bfHeader {mt} {
    if {[regexp {^(?:\}\s*)?else$} $mt]} {return 1}
    if {![regexp {^(?:\}\s*)?(?:(?:else\s+)?if|for|while)\s*(\(.*\))$} $mt -> p]} {return 0}
    # o parêntese da condição tem que fechar só no fim da linha
    set n 0
    set last [expr {[string length $p] - 1}]
    foreach b [regexp -all -inline -indices {[()]} $p] {
        set x [lindex $b 0]
        incr n [expr {[string index $p $x] eq "(" ? 1 : -1}]
        if {$n == 0 && $x < $last} {return 0}
    }
    return [expr {$n == 0}]
}

# A linha mt continua a instrução da anterior? (as duas já mascaradas)
proc qc::bfCont {id prev mt open} {
    if {$id eq "json"} {return 0}
    if {$id eq "css"} {return [expr {![regexp {[;\{\}]$} $prev]}]}
    if {[regexp {^(?:\?\.|\*\.|\.(?!\.)|\?|:(?!:)|&&|\|\||[+*/%](?!\+)|==|!=|<=|>=)} $mt]} {return 1}
    if {$id eq "groovy" && [regexp {^(?:import|package)\M} $prev]} {return 0}
    # em ( ) e [ ] cada linha é um item
    if {$open ne "\{"} {return [regexp {(?:&&|\|\||[?+=])$} $prev]}
    if {$id eq "groovy" && [regexp {,$} $prev]} {return 1}
    return [expr {[regexp {(?:[=+*%&|?]|[^-+]-|\\)$} $prev] && ![regexp {(?:\+\+)$} $prev]}]
}

# if(x){ -> if (x) {   }else{ -> } else {   (m = body com literais mascarados)
proc qc::bfSpacing {body m} {
    set at {}
    foreach re {
        {(?:^|[^.\w$])(?:if|for|while|switch|catch)()\(}
        {\)()\{}
        {\}()(?:else|catch|finally|while)\M}
        {(?:^|[^.\w$])(?:else|try|do|finally)()\{}
    } {
        foreach {- g} [regexp -all -inline -indices -- $re $m] {lappend at [lindex $g 0]}
    }
    foreach x [lsort -integer -decreasing -unique $at] {
        set body [string range $body 0 $x-1]\ [string range $body $x end]
    }
    return $body
}

# Chamada depois de digitar "}" (o cursor está logo depois dela).
proc qc::blockFormat {} {
    variable ed
    variable cfg
    set mode [lget closeFormat]
    if {!$cfg(closefmt) || $mode eq "" || [llength $::qc::mcur]} {return}
    lassign [split [$ed index insert] .] L col
    if {$L < 2 || [$ed get "insert -1c"] ne "\}"} {return}
    set text [$ed get 1.0 insert]
    if {[string length $text] > 200000} {return}
    set tail [$ed get insert "insert lineend"]
    set lines [split $text \n]
    set unit [bfUnit $lines [lget indent]]
    set tabs [lget useTabs]
    if {!$tabs} {
        set nt [llength [lsearch -all -glob $lines "\t*"]]
        set tabs [expr {$nt > 0 && $nt > [llength [lsearch -all -glob $lines " *"]]}]
    }
    if {[catch {bfFormat $::qc::lang $text $tail $unit $tabs $mode} r] || $r eq ""} {return}
    lassign $r first new
    set k $first
    set chg {}
    foreach n $new {
        set o [lindex $lines $k]
        incr k
        if {$n ne $o} {lappend chg $k $o $n}
    }
    if {![llength $chg]} {return}
    atomic {
        foreach {ln o n} $chg {
            set to [expr {$ln == $L ? "$ln.$col" : "$ln.end"}]
            regexp {^[ \t]*} $o wo
            regexp {^[ \t]*} $n wn
            if {[string range $o [string length $wo] end] eq [string range $n [string length $wn] end]} {
                # só o recuo: o resto da linha mantém o destaque
                $ed replace $ln.0 $ln.[string length $wo] $wn
            } else {
                $ed replace $ln.0 $to $n
            }
            if {$ln == $L} {$ed mark set insert $ln.[string length $n]}
        }
    }
    $ed see insert
}


# Backspace: apaga a seleção, ou o caractere anterior; num par vazio
# ("(|)", "\"|\"") apaga os dois.
proc qc::backspace {} {
    variable ed
    if {[llength [::qc::_edw tag ranges sel]]} {
        $ed delete sel.first sel.last
    } elseif {[$ed compare insert > 1.0]} {
        foldReveal "insert -1c"
        if {[$ed get "insert -1c" "insert +1c"] in [lget autoPairs]} {
            $ed delete "insert -1c" "insert +1c"
        } else {
            $ed delete "insert -1c"
        }
    }
    $ed see insert
}

proc qc::deleteFwd {} {
    variable ed
    if {[llength [::qc::_edw tag ranges sel]]} {
        $ed delete sel.first sel.last
    } else {
        foldReveal "insert +1c"
        $ed delete insert
    }
}

# ---------------------------------------------------------------------------
# Autocompletar (Ctrl+Espaço, ou sozinho ao digitar 3 letras)
# ---------------------------------------------------------------------------
# Sugestões, nesta ordem: palavras do arquivo aberto, palavras-chave da
# linguagem e, com uma pasta aberta, palavras dos arquivos da pasta com as
# extensões da linguagem corrente. "Palavra" é o token "word" da linguagem.
# O índice da pasta é montado aos poucos em segundo plano (sem travar a
# interface), reaproveitando os arquivos que não mudaram (mtime), e é
# refeito ao abrir/recarregar a pasta e ao salvar.

namespace eval qc {
    variable AC ;# popup: on, start (índice do início da palavra)...
    array set AC {on 0 start "" items {} after "" buf {} kw {} proj {} mem {} more {} moreMap {}}
    variable PX ;# PX(<arquivo>) = {mtime ext palavras}
    array set PX {}
    variable PW ;# PW(<ext>,<palavra>) = nº de arquivos com ela
    array set PW {}
    variable PL ;# PL(<ext>) = palavras de PW com essa extensão (cache)
    array set PL {}
    variable PS ;# varredura em andamento
    array set PS {root "" after "" dirs {} files {} seen {} n 0 done 0
        listed 0 paused 0 inline 0}
    variable PJ ;# PJ(<arquivo>) = mtime: arquivos na thread do índice
    array set PJ {}
    variable idxThread "?" ;# thread do índice; "?" = ainda não criada, "" = sem
    variable acSkipDirs {node_modules target build dist out _build __pycache__ venv
        project/target}
    variable acMaxFiles 5000
    variable acMaxSize 1000000
}

proc qc::acWordRe {{id ""}} {
    set tk [lget tokens $id]
    if {[dict exists $tk word]} {return [dict get $tk word]}
    return {[A-Za-z_][A-Za-z0-9_]*}
}

# Palavras distintas de um texto (3+ caracteres, com alguma letra, sem
# começar por dígito).
proc qc::acExtract {text {re ""}} {
    if {$re eq ""} {set re [acWordRe]}
    set n [expr {[lindex [regexp -about -- $re] 0] + 1}]
    set all [regexp -all -inline -- $re $text]
    set out {}
    for {set i 0} {$i < [llength $all]} {incr i $n} {
        set w [lindex $all $i]
        if {
            [string length $w] >= 3 && ![string is digit [string index $w 0]]
            && [regexp {[[:alpha:]]} $w]
        } {
            lappend out $w
        }
    }
    return [lsort -unique $out]
}

# Índice das palavras de cada buffer, mantido só nas linhas editadas:
#   TB(<ed>,acln)    lista (uma entrada por linha) das palavras da linha
#   TB(<ed>,acct)    dict palavra -> nº de ocorrências no buffer
#   TB(<ed>,acdirty) {primeira cauda}: linhas a refazer, como em hlDirty
#   TB(<ed>,acre)    regex de palavra com que o índice foi montado
# É montado em segundo plano (acStep, em etapas) e completado na hora se o
# popup abrir antes.

proc qc::acLineWords {line re n} {
    set out {}
    set all [regexp -all -inline -- $re $line]
    for {set i 0} {$i < [llength $all]} {incr i $n} {
        set w [lindex $all $i]
        if {
            [string length $w] >= 3 && ![string is digit [string index $w 0]]
            && [regexp {[[:alpha:]]} $w]
        } {
            lappend out $w
        }
    }
    return $out
}

# Atualiza o índice de $w; com $max > 0 processa no máximo $max linhas.
# Retorna 1 se ficou completo.
proc qc::acIndex {w {max 0}} {
    variable TB
    set re [acWordRe [expr {$w eq $::qc::ed ? "" : $TB($w,lang)}]]
    if {![info exists TB($w,acre)] || $TB($w,acre) ne $re} {
        set TB($w,acre) $re
        set TB($w,acln) {}
        set TB($w,acct) [dict create]
        set TB($w,acdirty) {1 0}
    }
    if {![info exists TB($w,acdirty)]} {return 1}
    lassign $TB($w,acdirty) first tail
    unset TB($w,acdirty)
    set nl [lindex [split [$w index end-1c] .] 0]
    set ln $TB($w,acln)
    set ct $TB($w,acct)
    unset TB($w,acln) TB($w,acct) ;# sem cópias ao alterar
    set oldEnd [expr {max($first - 2, [llength $ln] - $tail - 1)}]
    set last [expr {max($first - 1, $nl - $tail)}]
    set done 1
    if {$max > 0 && $last - $first + 1 > $max} {
        set last [expr {$first + $max - 1}]
        set done 0
    }
    foreach l [lrange $ln $first-1 $oldEnd] {
        foreach x $l {
            if {[dict get $ct $x] <= 1} {dict unset ct $x} else {dict incr ct $x -1}
        }
    }
    set new {}
    if {$last >= $first} {
        set n [expr {[lindex [regexp -about -- $re] 0] + 1}]
        set lines [split [$w get $first.0 "$last.0 lineend"] \n]
        if {![llength $lines]} {set lines [list ""]} ;# uma linha vazia
        foreach line $lines {
            set l [acLineWords $line $re $n]
            foreach x $l {dict incr ct $x}
            lappend new $l
        }
    }
    set TB($w,acln) [lreplace $ln[set ln {}] $first-1 $oldEnd {*}$new]
    set TB($w,acct) $ct
    if {!$done} {set TB($w,acdirty) [list [expr {$last + 1}] $tail]}
    return $done
}

# Agenda a montagem/atualização do índice em segundo plano.
proc qc::acSched {w {ms 800}} {
    variable TB
    if {[info exists TB($w,acafter)]} {return}
    # tclint-disable-next-line command-args
    set TB($w,acafter) [after $ms [list qc::acStep $w]]
}

proc qc::acStep {w} {
    variable TB
    unset -nocomplain TB($w,acafter)
    if {![winfo exists $w] || $w ne $::qc::ed} {return}
    if {![acIndex $w 1500]} {acSched $w 1}
}

# Parte da palavra antes do cursor ("" se o cursor não está numa palavra).
proc qc::acPrefix {} {
    set before [$::qc::ed get "insert linestart" insert]
    if {[regexp -- "(?:[acWordRe])\$" $before m]} {return $m}
    return ""
}

# Junta as fontes de sugestão ao abrir o popup (o filtro reaproveita).
# O hook acMembers da linguagem recebe o texto da linha antes da palavra e
# devolve os membros possíveis (ex.: depois de "fmt." no Go, "p->" no C);
# se houver, só eles são sugeridos.
# Cada membro é uma palavra ou {rótulo palavra ação} (como no acMore).
proc qc::acPool {} {
    variable AC
    variable ed
    variable H
    variable cfg
    variable PS
    variable TB
    set AC(mem) {}
    set AC(more) {}
    set AC(moreMap) [dict create]
    set h [hook acMembers]
    if {$h ne ""} {
        if {[catch {$h [$ed get "$AC(start) linestart" $AC(start)]} mem]} {
            set mem {}
        }
        if {[llength $mem]} {
            # itens {rótulo palavra ação}, como no acMore, ou só palavras
            foreach x $mem {
                if {[llength $x] == 3} {
                    lassign $x lbl w cmd
                    if {[dict exists $AC(moreMap) $lbl]} {continue}
                    dict set AC(moreMap) $lbl [list $w $cmd]
                    set x $lbl
                }
                lappend AC(mem) $x
            }
            return
        }
    }
    # hook acMore: {rótulo palavra ação} -- o rótulo aparece na lista, a
    # palavra é inserida e a ação (se houver) roda junto, no mesmo desfazer
    set h [hook acMore]
    if {$h ne ""} {
        if {[catch {$h [$ed get $AC(start) insert]} more]} {set more {}}
        foreach x $more {
            lassign $x lbl w cmd
            if {[dict exists $AC(moreMap) $lbl]} {continue}
            dict set AC(moreMap) $lbl [list $w $cmd]
            lappend AC(more) $lbl
        }
    }
    set re [acWordRe]
    acIndex $ed
    set buf [dict keys $TB($ed,acct)]
    # sem a palavra que está sendo digitada (se só existe ali)
    set col [lindex [split [$ed index insert] .] 1]
    set n [expr {[lindex [regexp -about -- $re] 0] + 1}]
    set all [regexp -all -inline -indices -- $re [$ed get "insert linestart" "insert lineend"]]
    for {set i 0} {$i < [llength $all]} {incr i $n} {
        lassign [lindex $all $i] a b
        if {$a < $col && $b + 1 >= $col} {
            set cur [$ed get "insert linestart +${a}c" "insert linestart +[expr {$b + 1}]c"]
            if {[dict exists $TB($ed,acct) $cur] && [dict get $TB($ed,acct) $cur] == 1} {
                set buf [lsearch -all -inline -exact -not $buf $cur]
            }
            break
        }
    }
    foreach w $::qc::tabs {
        if {$w ne $ed && $TB($w,lang) eq $::qc::lang} {
            acIndex $w
            lappend buf {*}[dict keys $TB($w,acct)]
        }
    }
    set AC(buf) [lsort -unique $buf]
    set AC(kw) [lsort [dict keys $H(words)]]
    set AC(proj) {}
    if {$cfg(folder) ne ""} {
        if {$PS(root) ne $cfg(folder)} {projIndexStart}
        foreach ext [lget ext] {lappend AC(proj) {*}[projWords $ext]}
    }
}

# Filtra pelo prefixo atual e mostra/atualiza o popup; 0 = nada a sugerir.
proc qc::acFilter {} {
    variable AC
    variable ed
    set p [acPrefix]
    if {[$ed index "insert -[string length $p]c"] ne $AC(start)} {
        acHide
        return 0
    }
    set g [string map {\\ \\\\ * \\* ? \\? [ \\[ ] \\]} $p]*
    set exact {}
    set rest {}
    set srcs [expr {[llength $AC(mem)] ? "mem" : {more buf kw proj}}]
    foreach src $srcs {
        foreach w [lsearch -all -inline -glob -nocase $AC($src) $g] {
            if {$src eq "more"} {
                # vêm antes das palavras do arquivo, que não se repetem;
                # sem rótulo, só se a palavra ainda não apareceu
                set word [lindex [dict get $AC(moreMap) $w] 0]
                if {$word eq $p && $w eq $word} {continue}
                if {$w eq $word && [info exists seen($word)]} {continue}
                set seen($word) 1
            } else {
                if {$w eq $p || [info exists seen($w)]} {continue}
                set seen($w) 1
            }
            if {[string match $g $w]} {lappend exact $w} else {lappend rest $w}
            if {[array size seen] >= 300} {break}
        }
    }
    set items [concat $exact $rest]
    if {![llength $items]} {
        acHide
        return 0
    }
    set AC(items) $items
    acPlace
    return 1
}

proc qc::acBuild {} {
    variable C
    set w .ac
    toplevel $w -background #555555 -bd 0
    wm withdraw $w
    wm overrideredirect $w 1
    catch {wm attributes $w -type popup_menu}
    listbox $w.l -font QcMono -background $C(gutbg) -foreground $C(edfg) \
        -selectbackground $C(sel) -selectforeground #ffffff -bd 0 \
        -highlightthickness 0 -activestyle none -exportselection 0 -takefocus 0
    pack $w.l -fill both -expand 1 -padx 1 -pady 1
    bind $w.l <ButtonPress-1> {qc::acAccept [%W nearest %y]; break}
    bind $w.l <MouseWheel> {%W yview scroll [expr {%D > 0 ? -3 : 3}] units; break}
    catch {bind $w.l <Button-4> {%W yview scroll -3 units; break}}
    catch {bind $w.l <Button-5> {%W yview scroll 3 units; break}}
}

proc qc::acPlace {} {
    variable AC
    variable ed
    set bb [$ed bbox $AC(start)]
    if {$bb eq ""} {set bb [$ed bbox insert]}
    if {$bb eq ""} {acHide; return}
    if {![winfo exists .ac]} {acBuild}
    set l .ac.l
    $l delete 0 end
    $l insert end {*}$AC(items)
    set wid 12
    foreach i $AC(items) {if {[string length $i] > $wid} {set wid [string length $i]}}
    $l configure -height [expr {min([llength $AC(items)], 10)}] -width [expr {min($wid + 1, 60)}]
    $l selection clear 0 end
    $l selection set 0
    $l activate 0
    $l see 0
    lassign $bb x y w h
    set rx [expr {[winfo rootx $ed] + $x - 3}]
    set ry [expr {[winfo rooty $ed] + $y + $h + 2}]
    update idletasks
    set ph [winfo reqheight .ac]
    set pw [winfo reqwidth .ac]
    if {$ry + $ph > [winfo vrootheight .]} {set ry [expr {$ry - $h - $ph - 4}]}
    if {$rx + $pw > [winfo vrootwidth .]} {set rx [expr {[winfo vrootwidth .] - $pw}]}
    wm geometry .ac +$rx+$ry
    if {!$AC(on)} {
        wm deiconify .ac
        raise .ac
        set AC(on) 1
    }
}

proc qc::acShow {manual} {
    variable AC
    variable ed
    if {[llength $::qc::mcur]} {return}
    set p [acPrefix]
    if {$p eq "" && !$manual} {return}
    set AC(start) [$ed index "insert -[string length $p]c"]
    acPool
    if {![acFilter] && $manual} {set ::qc::status "Nenhuma sugestão"}
}

proc qc::acHide {} {
    variable AC
    after cancel $AC(after)
    if {$AC(on)} {
        set AC(on) 0
        wm withdraw .ac
    }
}

proc qc::acMove {d} {
    set l .ac.l
    set n [$l size]
    set i [expr {[$l curselection] + $d}]
    if {abs($d) == 1} {
        set i [expr {($i + $n) % $n}] ;# setas dão a volta
    } else {
        set i [expr {max(0, min($n - 1, $i))}]
    }
    $l selection clear 0 end
    $l selection set $i
    $l activate $i
    $l see $i
}

proc qc::acAccept {{i ""}} {
    variable AC
    variable ed
    if {$i eq ""} {set i [.ac.l curselection]}
    set w [lindex $AC(items) $i]
    acHide
    focus $ed
    if {$w eq "" || [$ed compare insert < $AC(start)]} {return}
    set cmd ""
    if {[dict exists $AC(moreMap) $w]} {lassign [dict get $AC(moreMap) $w] w cmd}
    atomic {
        $ed delete $AC(start) insert
        $ed insert insert $w
        if {$cmd ne ""} {
            if {[catch {uplevel #0 $cmd} err]} {set ::qc::status $err}
        }
    }
    $ed see insert
}

# Alt+Enter: importa o nome no cursor (hook importName da linguagem).
proc qc::importAtCursor {} {
    variable ed
    focus $ed
    set h [hook importName]
    if {$h eq ""} {
        set ::qc::status "[lget name] não tem importação automática"
        return
    }
    set wd [wordAt insert]
    if {![llength $wd]} {
        set ::qc::status "Nenhum nome no cursor"
        return
    }
    if {[catch {$h [lindex $wd 0] [lindex $wd 1]} err]} {set ::qc::status $err}
}

# <KeyPress> do editor (bindtag QcComp, antes das demais).
proc qc::acKey {K A s} {
    variable AC
    if {$AC(on) && !($s & 0x0C)} {
        switch -- $K {
            Up {acMove -1; return -code break}
            Down {acMove 1; return -code break}
            Prior {acMove -9; return -code break}
            Next {acMove 9; return -code break}
            Return - KP_Enter - Tab {acAccept; return -code break}
            Escape {acHide; return -code break}
            Left - Right - Home - End {acHide}
        }
    } elseif {$AC(on) && ![regexp {_[LR]$} $K]} {
        acHide ;# Ctrl/Alt + tecla
    }
    # depois que a tecla for processada pelo editor: abre/atualiza o popup
    after cancel $AC(after)
    # tclint-disable-next-line command-args
    set AC(after) [after idle [list qc::acAfterKey $K $A $s]]
}

proc qc::acAfterKey {K A s} {
    variable AC
    variable cfg
    if {[llength $::qc::mcur]} {acHide; return}
    if {$s & 0x0C} {return}
    set typed [expr {$A ne "" && [string is print $A]}]
    # hook charTyped: reage ao caractere digitado (ex.: fechar a tag no
    # HTML); 1 = tratado
    set h [hook charTyped]
    if {$typed && $h ne ""} {
        if {[catch {$h $A} r]} {
            set r 0
        }
        if {$r eq "1"} {
            acHide
            return
        }
    }
    # "." ou "->" (acTrigger da linguagem) com membros conhecidos (hook
    # acMembers): abre a lista na hora
    set trig [expr {$typed && [hook acMembers] ne ""
        && [regexp -- [lget acTrigger] [$::qc::ed get "insert linestart" insert]]}]
    if {$AC(on)} {
        if {$typed || $K in {BackSpace Delete}} {
            if {[acPrefix] eq ""} {acHide} else {acFilter}
        }
        if {$AC(on) || !$trig} {return}
    }
    if {!$cfg(autocomp) || !$typed} {return}
    if {$trig && ![inLiteral "insert -1c"]} {
        set AC(start) [$::qc::ed index insert]
        acPool
        if {[llength $AC(mem)]} {acFilter}
        return
    }
    set p [acPrefix]
    if {[string length $p] < 3 || [string index $p end] ne $A} {return}
    if {[inLiteral "insert -[string length $p]c"]} {return}
    acShow 0
}

# --- índice das palavras da pasta aberta -----------------------------------

proc qc::projIndexStart {} {
    variable PS
    variable cfg
    after cancel $PS(after)
    if {$cfg(folder) eq "" || ![file isdirectory $cfg(folder)]} {projIndexClear; return}
    if {$PS(root) ne $cfg(folder)} {projIndexClear}
    set PS(root) $cfg(folder)
    set PS(dirs) [list $cfg(folder)]
    set PS(files) {}
    set PS(seen) [dict create]
    set PS(n) 0
    set PS(done) 0
    set PS(listed) 0
    set PS(paused) 0
    set PS(after) [after 50 {qc::projIndexStep}]
}

proc qc::projIndexClear {} {
    variable PS
    variable PX
    variable PW
    variable PL
    after cancel $PS(after)
    array set PS {root "" dirs {} files {} seen {} n 0 done 0 listed 0 paused 0}
    array unset ::qc::PJ
    array unset ::qc::PK
    array unset ::qc::DX
    array unset ::qc::DN
    array unset PX
    array unset PW
    array unset PL
}

# Um pedaço da varredura (~15 ms); reagenda a si mesmo até terminar.
proc qc::projIndexStep {} {
    variable PS
    variable PX
    variable acSkipDirs
    variable PJ
    variable acMaxFiles
    set t0 [clock milliseconds]
    while {[clock milliseconds] - $t0 < 15} {
        if {[llength $PS(files)]} {
            # fila da thread cheia: continua quando chegar um resultado
            if {!$PS(inline) && [array size PJ] >= 8} {
                set PS(paused) 1
                return
            }
            set PS(files) [lassign $PS(files) f]
            dict set PS(seen) $f 1
            if {$PS(inline) || ![projIndexSend $f]} {projIndexFile $f}
        } elseif {[llength $PS(dirs)] && $PS(n) < $acMaxFiles} {
            set PS(dirs) [lassign $PS(dirs) d]
            foreach p [lsort [glob -nocomplain -directory $d -types d *]] {
                set rel [string range $p [string length $PS(root)]+1 end]
                if {[file tail $p] ni $acSkipDirs && $rel ni $acSkipDirs} {
                    lappend PS(dirs) $p
                }
            }
            foreach p [glob -nocomplain -directory $d -types f *] {
                if {$PS(n) >= $acMaxFiles} {break}
                if {[langForFileAny $p] ne ""} {
                    lappend PS(files) $p
                    incr PS(n)
                }
            }
        } else {
            # fim: esquece os arquivos que sumiram
            foreach f [array names PX] {
                if {![dict exists $PS(seen) $f]} {projForget $f}
            }
            set PS(seen) {}
            set PS(listed) 1
            set PS(done) [expr {![array size PJ]}]
            return
        }
    }
    set PS(after) [after 5 {qc::projIndexStep}]
}

# Indexa o arquivo agora, nesta thread.
proc qc::projIndexFile {f} {
    variable PX
    variable PJ
    unset -nocomplain PJ($f) ;# um resultado atrasado da thread não vale mais
    set mt [projIndexCheck $f]
    if {$mt eq ""} {return}
    set id [langForFileAny $f]
    if {$id eq "" || [catch {readFile $f} data]} {projForget $f; return}
    set id [langForFile $f $data]
    projIndexSet $f $mt {*}[projIndexData $data $id]
}

# mtime do arquivo, ou "" se não há o que indexar (sumiu, grande demais ou
# sem mudança desde a última vez).
proc qc::projIndexCheck {f} {
    variable PX
    variable acMaxSize
    if {[catch {file mtime $f} mt] || [catch {file size $f} sz] || $sz > $acMaxSize} {
        projForget $f
        return ""
    }
    if {[info exists PX($f)] && [lindex $PX($f) 0] == $mt} {return ""}
    return $mt
}

# {palavras definições} do texto: a parte demorada, sem estado do editor
# (roda também na thread do índice).
proc qc::projIndexData {data id} {
    set tk [lget tokens $id]
    set re [expr {[dict exists $tk word] ? [dict get $tk word] : {[A-Za-z_][A-Za-z0-9_]*}}]
    return [list [acExtract $data $re] [defsIn $data $id]]
}

proc qc::projIndexSet {f mt words defs} {
    variable PX
    variable PW
    variable PL
    variable PK
    projForget $f
    set ext [string tolower [file extension $f]]
    set PX($f) [list $mt $ext $words]
    defIndexSet $f $defs
    foreach w $words {incr PW($ext,$w)}
    unset -nocomplain PL($ext) PK($ext)
    unusedSched
}

# --- thread do índice ---
# Um arquivo grande leva centenas de ms para indexar; com o pacote Thread
# isso é feito fora da thread da janela. Sem ele (ou se algo falhar), a
# varredura indexa aqui mesmo, um arquivo por vez.

# Cria a thread, que carrega este mesmo arquivo sem o Tk; "" = sem thread.
proc qc::idxThreadId {} {
    variable idxThread
    if {$idxThread ne "?"} {return $idxThread}
    set idxThread ""
    if {[catch {package require Thread}]} {return ""}
    if {[catch {thread::create} th]} {return ""}
    set idxThread $th
    thread::send -async $th [list set ::idxMain [thread::id]]
    thread::send -async $th [list set ::idxScript $::qc::scriptPath]
    thread::send -async $th {
        if {[catch {
            package provide Tk $tcl_patchLevel
            foreach c {bind event option font image wm winfo} {
                proc $c args {}
            }
            set ::qc_nomain 1
            source -encoding utf-8 $::idxScript
            set ::qc::scriptPath $::idxScript
            qc::loadLanguageFiles
        } err]} {
            namespace eval ::qc {proc idxWork args {}}
            thread::send -async $::idxMain [list qc::idxFailed $err]
        }
    }
    return $th
}

# Manda o arquivo para a thread; 0 = sem thread (quem chamou indexa).
proc qc::projIndexSend {f} {
    variable PJ
    set th [idxThreadId]
    if {$th eq ""} {return 0}
    set mt [projIndexCheck $f]
    if {$mt eq ""} {return 1}
    if {[info exists PJ($f)] && $PJ($f) == $mt} {return 1}
    # a linguagem depende da configuração: é decidida aqui
    set id [langForFile $f]
    if {$id eq ""} {projForget $f; return 1}
    if {[catch {thread::send -async $th [list qc::idxWork $f $mt $id]}]} {
        idxFailed "thread encerrada"
        return 0
    }
    set PJ($f) $mt
    return 1
}

# (na thread) indexa e devolve o resultado.
proc qc::idxWork {f mt id} {
    set bad [catch {projIndexData [readFile $f] $id} res]
    # a janela pode ter fechado enquanto isso
    catch {thread::send -async $::idxMain [list qc::projIndexDone $f $mt $bad $res]}
}

proc qc::projIndexDone {f mt bad res} {
    variable PS
    variable PJ
    if {[info exists PJ($f)] && $PJ($f) == $mt} {
        unset PJ($f)
        if {$bad} {projIndexFile $f} else {projIndexSet $f $mt {*}$res}
    }
    if {$PS(paused)} {
        set PS(paused) 0
        after cancel $PS(after)
        set PS(after) [after 0 {qc::projIndexStep}]
    } elseif {$PS(listed) && ![array size PJ]} {
        set PS(done) 1
    }
}

# A thread não serve: o que estava com ela volta para a fila desta.
proc qc::idxFailed {err} {
    variable PS
    set ::qc::idxThread ""
    projIndexRequeue
    if {$PS(root) ne "" && !$PS(done)} {
        after cancel $PS(after)
        set PS(after) [after 5 {qc::projIndexStep}]
    }
}

proc qc::projIndexRequeue {} {
    variable PS
    variable PJ
    if {[array size PJ]} {
        # se a listagem já tinha acabado, os arquivos em PX continuam valendo
        if {$PS(listed)} {
            foreach f [array names ::qc::PX] {dict set PS(seen) $f 1}
            set PS(listed) 0
        }
        set PS(files) [concat [array names PJ] $PS(files)]
        array unset PJ
    }
    set PS(paused) 0
}

proc qc::projForget {f} {
    variable PX
    unset -nocomplain ::qc::PJ($f)
    variable PW
    variable PL
    variable PK
    if {![info exists PX($f)]} {return}
    lassign $PX($f) - ext words
    foreach w $words {
        if {[incr PW($ext,$w) -1] <= 0} {unset PW($ext,$w)}
    }
    unset PX($f)
    defForget $f
    unset -nocomplain PL($ext) PK($ext)
}

proc qc::projWords {ext} {
    variable PW
    variable PL
    if {![info exists PL($ext)]} {
        set n [string length $ext]
        set PL($ext) [lsort [lmap k [array names PW $ext,*] {string range $k $n+1 end}]]
    }
    return $PL($ext)
}

# ---------------------------------------------------------------------------
# Ir para definição (F12) e dica ao passar o mouse
# ---------------------------------------------------------------------------
# Definições: palavras de defWords seguidas de um nome (ex.: "proc nome",
# "let rec nome", "(define (nome") e as regexes de defPatterns. Os arquivos
# da pasta entram no índice junto com a varredura do autocompletar
# (DX(<arquivo>) = definições, DN(<nome>) = arquivos que o definem); as abas
# abertas são lidas na hora, porque podem ter alterações não salvas.
# Cada definição: {nome linha coluna textoDaLinha comentáriosAcima}.

namespace eval qc {
    variable DX
    variable DN
    variable DR ;# DR(<lang>) = regexes de definição compiladas
    array set DX {}
    array set DN {}
    array set DR {}
    variable navStack {} ;# posições para o Alt+←
    variable tipAfter ""
    variable tipKey ""
    variable linkKey "" ;# palavra sublinhada com Ctrl: {palavra início}
}

proc qc::defRegexes {id} {
    variable DR
    if {[info exists DR($id)]} {return $DR($id)}
    set tk [lget tokens $id]
    set wre [expr {[dict exists $tk word] ? [dict get $tk word] : {[A-Za-z_][A-Za-z0-9_]*}}]
    set res {}
    set dw [lget defWords $id]
    if {[llength $dw]} {
        set alt [join [lmap w $dw {reQuote $w}] |]
        set custom [lget defWordsRe $id]
        if {$custom ne ""} {
            lappend res [string map [list %W $alt %N $wre] $custom]
        } else {
            # "let rec x", "module type S", "type 'a t", "(define (f"
            lappend res "(?:^|\[^\\w-\])(?:$alt)(?:\[ \\t\]+(?:$alt))*\\s+(?:'\\w+\[ \\t\]+)?\\(?($wre)"
        }
    }
    lappend res {*}[lget defPatterns $id]
    set out {}
    foreach re $res {
        if {[catch {regexp -about -- $re} ab] || [lindex $ab 0] < 1} {continue}
        lappend out $re [expr {[lindex $ab 0] + 1}]
    }
    # palavras-chave não são nomes de definição (builtins podem ser)
    set kw {}
    set wd [lget words $id]
    if {[dict exists $wd keyword]} {
        foreach w [dict get $wd keyword] {dict set kw $w 1}
    }
    set p [regsub {(.)\1+$} [lget comment $id] {\1}]
    set DR($id) [list $out $kw $p [lget commentEnd $id]]
    return $DR($id)
}

# Nome usado no índice: sem o qualificador (::ns::proc -> proc).
proc qc::defKey {name} {
    return [regsub {^.*::} $name {}]
}

# Lista de definições de um texto: {nome linha coluna assinatura comentários
# docstring qualificado}. Com qual=1 (índice de biblioteca) o hook defQual da
# linguagem dá o nome completo; "" descarta a definição (ex.: interna).
proc qc::defsIn {text id {qual 0}} {
    lassign [defRegexes $id] res kw cpre cend
    if {![llength $res]} {return {}}
    set qh [expr {$qual ? [hook defQual $id] : ""}]
    set sh [hook sigMore $id]
    set dstr [lget docString $id]
    set lines [split $text \n]
    set starts {}
    set o 0
    foreach ln $lines {
        lappend starts $o
        incr o [expr {[string length $ln] + 1}]
    }
    array set info {}
    set cands [defCands $text $id info]
    set out {}
    set seen {}
    foreach {raw a} $cands {
        set key [defKey $raw]
        if {$key eq "" || [dict exists $kw $key] || [dict exists $seen $a,$key]} {continue}
        dict set seen $a,$key 1
        set L [lsearch -bisect -integer $starts $a]
        set col [expr {$a - [lindex $starts $L]}]
        set q ""
        if {$qual} {
            set q [expr {$qh ne "" ? [$qh $lines $L $raw] : $key}]
            if {$q eq ""} {continue}
        }
        if {[info exists info($a,$raw)]} {
            # assinatura e doc prontas (nomes gerados, ex.: record)
            lassign $info($a,$raw) sig post
            lappend out [list $key [expr {$L + 1}] $col $sig {} $post $q]
            continue
        }
        lassign [defSig $lines $L $col] sig E
        # hook sigMore: estende a assinatura (ex.: campos de um struct)
        if {$sh ne ""} {lassign [$sh $lines $L $col $sig $E] sig E}
        set post [expr {$dstr ? [defDocString $lines $E] : {}}]
        lappend out [list $key [expr {$L + 1}] $col $sig \
            [defDoc $lines $L $cpre $cend] $post $q]
    }
    return $out
}

# Candidatos a definição {nome posição ...}: das regexes e do hook
# defsExtra da linguagem (nomes criados sem aparecer depois de uma palavra
# de definição, ex.: acessores do define-record-type do Scheme). No
# defsExtra a posição pode ser {posição assinatura ?doc?}: a assinatura
# (e as linhas de doc) vão para infoVar(<posição>,<nome>) e substituem as
# lidas do código.
proc qc::defCands {text id {infoVar ""}} {
    if {$infoVar ne ""} {upvar 1 $infoVar info}
    set cands {}
    foreach {re step} [lindex [defRegexes $id] 0] {
        set m [regexp -all -inline -indices -line -- $re $text]
        for {set i 0} {$i < [llength $m]} {incr i $step} {
            lassign [lindex $m $i+1] a z
            if {$a < 0} {continue}
            lappend cands [string range $text $a $z] $a
        }
    }
    set xh [hook defsExtra $id]
    if {$xh ne "" && ![catch {$xh $text} extra]} {
        foreach {nm a} $extra {
            if {[llength $a] > 1} {
                set info([lindex $a 0],$nm) [lrange $a 1 2]
                set a [lindex $a 0]
            }
            lappend cands $nm $a
        }
    }
    return $cands
}

# Assinatura: a linha da definição e, se os parênteses abertos a partir do
# nome continuarem abertos, as seguintes (até 8). Devolve {texto últimaLinha}.
# Linhas longas (arquivos minificados: o arquivo todo numa linha) entram só
# num trecho a partir da definição; senão cada definição guardaria a linha
# inteira e o índice da pasta cresceria sem limite.
proc qc::defSig {lines L col} {
    set max 200
    set line [lindex $lines $L]
    if {$col > 0 && [string index $line $col-1] eq "("} {incr col -1}
    if {[string length $line] > $max} {
        set line [string range $line $col [expr {$col + $max - 1}]]…
        set col 0
    }
    set rest [string range $line $col end]
    set depth [expr {[regexp -all {\(} $rest] - [regexp -all {\)} $rest]}]
    set sig [list [string trim $line]]
    set E $L
    while {$depth > 0 && $E + 1 < [llength $lines]} {
        incr E
        set ln [lindex $lines $E]
        if {[string length $ln] > $max} {set ln [string range $ln 0 $max-1]…}
        if {$E < $L + 8} {lappend sig "  [string trim $ln]"}
        incr depth [expr {[regexp -all {\(} $ln] - [regexp -all {\)} $ln]}]
        if {$E >= $L + 30} {break}
    }
    if {$E >= $L + 8} {lappend sig "  …"}
    return [list [join $sig \n] $E]
}

# Docstring (Scheme): string que começa na linha seguinte à assinatura.
proc qc::defDocString {lines E} {
    set t [string trim [lindex $lines [incr E]]]
    if {[string index $t 0] ne "\""} {return {}}
    set out {}
    set t [string range $t 1 end]
    while {[llength $out] < 12} {
        if {[regexp {^((?:[^"\\]|\\.)*)"} $t -> body]} {
            lappend out [string trim $body]
            break
        }
        lappend out [string trim $t]
        if {[incr E] >= [llength $lines]} {break}
        set t [lindex $lines $E]
    }
    return [lmap l $out {string map {\\" \" \\\\ \\} $l}]
}

# Comentários logo acima da linha L (índice 0; pode haver uma linha em
# branco entre eles): linhas com o prefixo de comentário ou um bloco
# terminado em */ ou commentEnd. Linhas só com o prefixo no começo e no fim
# do bloco são descartadas.
proc qc::defDoc {lines L cpre cend} {
    set doc {}
    set k [expr {$L - 1}]
    set t [string trim [lindex $lines $k]]
    # aceita uma linha em branco entre o comentário e a definição
    if {$t eq "" && $k > 0} {
        set t [string trim [lindex $lines [incr k -1]]]
    }
    set ends [list */]
    if {$cend ne ""} {lappend ends $cend}
    set block 0
    foreach e $ends {
        if {$t ne "" && [string match "*$e" $t]} {set block 1}
    }
    while {$k >= 0 && [llength $doc] < 60} {
        set t [string trim [lindex $lines $k]]
        if {[string length $t] > 200} {set t [string range $t 0 199]…}
        if {$block} {
            set doc [linsert $doc 0 $t]
            if {[string match "/\\**" $t] || ($cend ne "" && [string first $cpre $t] == 0)} {break}
        } elseif {$cpre ne "" && [string first $cpre $t] == 0} {
            set doc [linsert $doc 0 $t]
        } else {
            break
        }
        incr k -1
    }
    if {$block || ![llength $doc]} {return [lrange $doc 0 9]}
    # parágrafos separados por linhas só com o prefixo; sem os de copyright
    # e licença
    set pr [regsub {(.)\1+$} $cpre {\1}]
    set paras {}
    set cur {}
    foreach t $doc {
        if {[string trim $t "$pr "] eq ""} {
            if {[llength $cur]} {lappend paras $cur; set cur {}}
        } else {
            lappend cur $t
        }
    }
    if {[llength $cur]} {lappend paras $cur}
    set out {}
    foreach p $paras {
        if {[regexp -nocase {copyright|license|warrant|\$Id|RCS:} [join $p]]} {continue}
        if {[llength $out]} {lappend out $pr}
        lappend out {*}$p
    }
    set out [lrange $out 0 9]
    while {[llength $out] && [lindex $out end] eq $pr} {set out [lrange $out 0 end-1]}
    return $out
}

proc qc::defIndexSet {f defs} {
    variable DX
    variable DN
    defForget $f
    if {![llength $defs]} {return}
    set DX($f) $defs
    foreach d $defs {dict set DN([lindex $d 0]) $f 1}
}

proc qc::defForget {f} {
    variable DX
    variable DN
    if {![info exists DX($f)]} {return}
    foreach d $DX($f) {
        set k [lindex $d 0]
        if {[info exists DN($k)]} {
            dict unset DN($k) $f
            if {![dict size $DN($k)]} {unset DN($k)}
        }
    }
    unset DX($f)
}

# Definições de name: aba ativa, outras abas da mesma linguagem e arquivos
# da pasta. Cada item: {arquivo editor nome linha coluna texto doc}
# (editor = "" para arquivo que não está aberto). at = início do nome no
# editor ativo: o hook defsAt da linguagem pode responder pelo contexto
# (ex.: "pacote.Nome" no Go); "-" = busca normal.
proc qc::findDefs {name {at ""}} {
    variable DX
    variable DN
    variable PS
    variable cfg
    variable TB
    set id $::qc::lang
    if {$at ne ""} {
        set h [hook defsAt $id]
        if {$h ne "" && ![catch {$h $name $at} r] && $r ne "-"} {return $r}
    }
    set key [defKey $name]
    set out {}
    set open {}
    set ws [list $::qc::ed]
    foreach w $::qc::tabs {if {$w ne $::qc::ed} {lappend ws $w}}
    foreach w $ws {
        if {$TB($w,file) ne ""} {dict set open $TB($w,file) 1}
        if {$TB($w,lang) ne $id} {continue}
        foreach d [defsIn [$w get 1.0 end-1c] $id] {
            if {[lindex $d 0] eq $key} {lappend out [list $TB($w,file) $w {*}$d]}
        }
    }
    if {$cfg(folder) ne "" && $PS(root) ne $cfg(folder)} {projIndexStart}
    if {[info exists DN($key)]} {
        set exts [lget ext]
        foreach f [lsort [dict keys $DN($key)]] {
            if {
                [dict exists $open $f]
                || [string tolower [file extension $f]] ni $exts
            } {continue}
            foreach d $DX($f) {
                if {[lindex $d 0] eq $key} {lappend out [list $f "" {*}$d]}
            }
        }
    }
    # bibliotecas importadas pelo código (hook importFiles): achadas mesmo
    # sem pasta aberta; se a definição estiver numa delas, as de arquivos
    # que não são importados (ex.: cópias antigas) ficam de fora
    set h [hook importFiles $id]
    if {$h ne "" && ![catch {$h [$::qc::ed get 1.0 end-1c] $TB($::qc::ed,file)} libs]} {
        set have $open
        foreach d $out {dict set have [lindex $d 0] 1}
        foreach f $libs {
            if {[dict exists $have $f] || [info exists DX($f)]} {continue}
            foreach d [importDefs $f $id] {
                if {[lindex $d 0] eq $key} {lappend out [list $f "" {*}$d]}
            }
        }
        set mine [lmap d $out {
            if {[lindex $d 1] ne $::qc::ed && [lindex $d 0] ni $libs} {continue}
            set d
        }]
        if {[llength $mine] && [llength $mine] < [llength $out]} {
            foreach d $mine {
                if {[lindex $d 1] ne $::qc::ed} {set out $mine; break}
            }
        }
    }
    if {![llength $out]} {set out [apiDefs $id $name]}
    return $out
}

# Definições de um arquivo importado fora da pasta aberta (cache por mtime).
proc qc::importDefs {f id} {
    variable IMPD
    if {[catch {file mtime $f} mt]} {return {}}
    if {[info exists IMPD($f)] && [lindex $IMPD($f) 0] == $mt} {return [lindex $IMPD($f) 1]}
    if {[catch {readFile $f} data]} {return {}}
    set defs [defsIn $data $id]
    set IMPD($f) [list $mt $defs]
    return $defs
}

# --- índice de biblioteca ---------------------------------------------------
# Definições das bibliotecas instaladas da linguagem (hook apiSources: lista
# de arquivos e pastas). Indexadas em segundo plano na primeira consulta;
# AX(<lang>) = dicionário nome completo -> itens no formato de findDefs.
# Itens sem código-fonte (ex.: procedimentos do Guile escritos em C) têm
# linha 0. O hook apiParse lê formatos próprios (ex.: guile-procedures.txt).

namespace eval qc {
    variable AX
    variable AS ;# AS(<lang>,todo|dirs|done): varredura
    array set AX {}
    array set AS {}
}

proc qc::apiStart {id} {
    variable AS
    variable AX
    if {[info exists AS($id,done)]} {return}
    set AS($id,done) 0
    set AX($id) [dict create]
    set AS($id,todo) {}
    set AS($id,dirs) {}
    set AS($id,n) 0
    set h [hook apiSources $id]
    if {$h eq "" || [catch {$h} srcs]} {
        set AS($id,done) 1
        return
    }
    foreach p $srcs {
        if {[file isdirectory $p]} {
            lappend AS($id,dirs) $p
        } elseif {[file isfile $p]} {
            lappend AS($id,todo) $p
        }
    }
    # tclint-disable-next-line command-args
    after 200 [list qc::apiStep $id]
}

proc qc::apiStep {id} {
    variable AS
    variable acMaxSize
    set exts [lget ext $id]
    set t0 [clock milliseconds]
    while {[clock milliseconds] - $t0 < 15} {
        if {[llength $AS($id,todo)]} {
            set AS($id,todo) [lassign $AS($id,todo) f]
            catch {apiIndexFile $id $f}
        } elseif {[llength $AS($id,dirs)] && $AS($id,n) < 5000} {
            set AS($id,dirs) [lassign $AS($id,dirs) d]
            foreach p [lsort [glob -nocomplain -directory $d -types d *]] {
                lappend AS($id,dirs) $p
            }
            foreach p [lsort [glob -nocomplain -directory $d -types f *]] {
                if {
                    [string tolower [file extension $p]] in $exts
                    && ![catch {file size $p} sz] && $sz <= $acMaxSize
                } {
                    lappend AS($id,todo) $p
                    incr AS($id,n)
                }
            }
        } else {
            set AS($id,done) 1
            return
        }
    }
    # tclint-disable-next-line command-args
    after 5 [list qc::apiStep $id]
}

proc qc::apiIndexFile {id f} {
    variable AX
    set data [readFile $f]
    set h [hook apiParse $id]
    set items -
    if {$h ne ""} {set items [$h $f $data]}
    if {$items eq "-"} {
        set items {}
        foreach d [defsIn $data $id 1] {
            lappend items [list [lindex $d end] [list $f "" {*}$d]]
        }
    }
    foreach it $items {
        lassign $it q item
        dict lappend AX($id) $q $item
    }
}

# Nome completo procurado no índice (sem "::" no começo).
proc qc::apiDefs {id name} {
    variable AX
    apiStart $id
    set q [regsub {^::} $name {}]
    if {![info exists AX($id)] || ![dict exists $AX($id) $q]} {return {}}
    return [dict get $AX($id) $q]
}

# Palavra (pela regex "word" da linguagem) na posição idx do editor:
# {palavra início fim}. after=1 aceita o cursor logo depois da palavra.
proc qc::wordAt {idx {after 1}} {
    variable ed
    lassign [split [$ed index $idx] .] l c
    set line [$ed get $l.0 "$l.0 lineend"]
    foreach r [regexp -all -inline -indices -- [acWordRe] $line] {
        lassign $r a z
        if {$c >= $a && ($c <= $z || ($after && $c == $z + 1))} {
            return [list [string range $line $a $z] $l.$a $l.[expr {$z + 1}]]
        }
    }
    return {}
}

# Tira da lista a própria definição em que o cursor/mouse está.
proc qc::defsElsewhere {defs at} {
    lassign [split $at .] l c
    set out {}
    foreach d $defs {
        lassign $d f w - dl dc
        if {$w eq $::qc::ed && $dl == $l && $dc == $c} {continue}
        lappend out $d
    }
    return $out
}

proc qc::defLabel {d} {
    lassign $d f w name line
    if {$line == 0} {return "[file tail $f] (embutido, sem código-fonte)"}
    return "[expr {$f eq "" ? "Sem título" : [file tail $f]}]:$line"
}

# Só as definições que têm código-fonte para abrir.
proc qc::defsWithSource {defs} {
    lmap d $defs {if {[lindex $d 3] == 0} {continue}; set d}
}

# F12 (idx = insert) ou Ctrl+clique (idx = @x,y).
proc qc::goToDefinition {{idx insert}} {
    variable ed
    focus $ed
    set wd [wordAt $idx [expr {$idx eq "insert"}]]
    if {![llength $wd]} {
        set ::qc::status "Nenhum nome no cursor"
        return
    }
    lassign $wd name a
    set all [findDefs $name $a]
    set others [defsElsewhere $all $a]
    set defs [defsWithSource $others]
    if {![llength $defs]} {
        set ::qc::status [expr {
            [llength $others] ? "$name é embutido (sem código-fonte)"
            : [llength $all] ? "Já está na definição de $name"
            : "Definição de $name não encontrada"
        }]
        return
    }
    if {[llength $defs] == 1} {
        gotoDef [lindex $defs 0]
        return
    }
    # várias: menu para escolher, na posição do cursor
    set m .defpop
    destroy $m
    menu $m -tearoff 0
    foreach d $defs {
        set txt [lindex [split [lindex $d 5] \n] 0]
        if {[string length $txt] > 70} {set txt "[string range $txt 0 68]…"}
        $m add command -label "[defLabel $d]   $txt" -command [list qc::gotoDef $d]
    }
    set bb [$ed bbox $a]
    if {![llength $bb]} {set bb {0 0 0 0}}
    tk_popup $m [expr {[winfo rootx $ed] + [lindex $bb 0]}] \
        [expr {[winfo rooty $ed] + [lindex $bb 1] + [lindex $bb 3]}]
}

# Ctrl+F12: campos e métodos do tipo do nome no cursor (hook typeMembers da
# linguagem: {título {{rótulo definição} ...}}), num menu para ir até eles.
proc qc::typeMembers {} {
    variable ed
    focus $ed
    set h [hook typeMembers]
    if {$h eq ""} {
        set ::qc::status "[lget name]: membros do tipo não disponíveis"
        return
    }
    set wd [wordAt insert]
    if {![llength $wd]} {
        set ::qc::status "Nenhum nome no cursor"
        return
    }
    lassign $wd name a
    set ::qc::status "Procurando membros de $name…"
    update idletasks
    if {[catch {$h $name $a} res] || ![llength [lindex $res 1]]} {
        set ::qc::status "Tipo de $name não identificado (ou sem campos/métodos)"
        return
    }
    lassign $res title items
    set m .defpop
    destroy $m
    menu $m -tearoff 0
    $m add command -label "$title — [llength $items] membros" -state disabled
    $m add separator
    set i 0
    foreach it $items {
        lassign $it lbl d
        if {[string length $lbl] > 100} {set lbl "[string range $lbl 0 98]…"}
        set cb [expr {$i > 0 && $i % 40 == 0}]
        $m add command -label $lbl -command [list qc::gotoDef $d] -columnbreak $cb
        incr i
    }
    set ::qc::status "$title: [llength $items] membros"
    set bb [$ed bbox $a]
    if {![llength $bb]} {set bb {0 0 0 0}}
    tk_popup $m [expr {[winfo rootx $ed] + [lindex $bb 0]}] \
        [expr {[winfo rooty $ed] + [lindex $bb 1] + [lindex $bb 3]}]
}

# --- TODO/FIXME nos comentários ---------------------------------------------

namespace eval qc {
    variable todoRe {\m(?:TODO|FIXME|XXX|HACK|BUG)\M}
}

# Menu com os TODOs do arquivo (marcados pelo destaque); escolher um leva
# até a linha.
proc qc::todoList {} {
    variable ed
    variable TB
    # termina o destaque que estiver pela metade (etapas)
    set n 0
    while {[info exists TB($ed,dirty)] && [incr n] < 1000} {highlight inc}
    set rs [::qc::_edw tag ranges todo]
    if {![llength $rs]} {
        set ::qc::status "Nenhum TODO neste arquivo"
        return
    }
    set m .todopop
    destroy $m
    menu $m -tearoff 0
    set k 0
    foreach {a b} $rs {
        if {[incr k] > 60} {
            $m add command -label "… mais [expr {[llength $rs] / 2 - 60}]" -state disabled
            break
        }
        set line [lindex [split $a .] 0]
        set txt [string trim [$ed get $a $b]]
        if {[string length $txt] > 80} {set txt "[string range $txt 0 78]…"}
        $m add command -label [format "%5d   %s" $line $txt] \
            -command [list qc::todoGo $a]
    }
    set bb [$ed bbox insert]
    if {![llength $bb]} {set bb {0 0 0 0}}
    tk_popup $m [expr {[winfo rootx $ed] + [lindex $bb 0]}] \
        [expr {[winfo rooty $ed] + [lindex $bb 1] + [lindex $bb 3]}]
}

proc qc::todoGo {idx} {
    navPush
    lassign [split $idx .] line col
    gotoLine $line $col
}

# --- definições não usadas ---------------------------------------------------
# Uma definição (proc, função, define…) cujo nome só aparece nas próprias
# definições recebe a tag unused (cor apagada). Contam como uso: qualquer
# ocorrência da palavra no arquivo (inclusive em strings e comentários, para
# não marcar callbacks como "-command qc::x"), nas outras abas abertas e nos
# arquivos da pasta (índice do autocompletar). Nomes qualificados contam
# pelo nome sem o namespace (qc::x = x). É uma heurística: nomes montados em
# tempo de execução ("cmd$tipo") não são vistos.

namespace eval qc {
    variable PK ;# PK(<ext>) = dict nome sem namespace -> palavras da pasta
    array set PK {}
    variable unusedAfter ""
    variable unusedSkip {main}
}

proc qc::unusedSched {{ms 700}} {
    variable unusedAfter
    after cancel $unusedAfter
    set unusedAfter [after $ms qc::unusedUpdate]
}

# dict nome sem namespace -> nº de ocorrências, a partir de um dict
# palavra -> nº.
proc qc::unusedKeys {ct} {
    set out [dict create]
    dict for {w n} $ct {dict incr out [defKey $w] $n}
    return $out
}

proc qc::unusedFolderKeys {ext} {
    variable PW
    variable PK
    if {![info exists PK($ext)]} {
        set n [string length $ext]
        set d [dict create]
        foreach k [array names PW $ext,*] {
            dict lappend d [defKey [string range $k $n+1 end]] [string range $k $n+1 end]
        }
        set PK($ext) $d
    }
    return $PK($ext)
}

# Lista {nome início fim} das definições não usadas do editor w.
proc qc::unusedFind {w} {
    variable TB
    variable PW
    variable PX
    variable unusedSkip
    set id $TB($w,lang)
    if {$id eq ""} {set id $::qc::lang}
    if {$id eq ""} {return {}}
    lassign [defRegexes $id] res kw
    if {![llength $res]} {return {}}
    set text [$w get 1.0 end-1c]
    set cands [defCands $text $id]
    if {![llength $cands]} {return {}}
    # ocorrências no arquivo (índice do autocompletar, completado na hora)
    while {![acIndex $w 5000]} {}
    set here [unusedKeys $TB($w,acct)]
    # outras abas abertas (índice delas, se já foi montado)
    set others [dict create]
    foreach t $::qc::tabs {
        if {$t ne $w && [info exists TB($t,acct)] && ![info exists TB($t,acdirty)]} {
            dict for {k n} [unusedKeys $TB($t,acct)] {dict incr others $k $n}
        }
    }
    # arquivos da pasta, menos a versão gravada deste arquivo
    set f $TB($w,file)
    set ext [string tolower [file extension $f]]
    if {$ext eq ""} {set ext [string tolower [lindex [lget ext $id] 0]]}
    set fk [unusedFolderKeys $ext]
    set mine [expr {$f ne "" && [info exists PX($f)] ? [lindex $PX($f) 2] : {}}]
    # definições por nome
    set defs [dict create]
    set seen {}
    # hook unusedSkip: nomes que não devem ser julgados (ex.: exportados)
    set uh [hook unusedSkip $id]
    foreach {raw a} $cands {
        set key [defKey $raw]
        if {
            [string length $key] < 3 || [dict exists $kw $key] || $key in $unusedSkip
            || [dict exists $seen $a] || ($uh ne "" && [$uh $key])
        } {continue}
        dict set seen $a 1
        dict lappend defs $key [list $raw $a]
    }
    set starts {}
    set o 0
    foreach ln [split $text \n] {
        lappend starts $o
        incr o [expr {[string length $ln] + 1}]
    }
    set out {}
    dict for {key ds} $defs {
        set n [expr {[dict exists $here $key] ? [dict get $here $key] : 0}]
        # n = 0: o nome não casa com a regex de palavra; não dá para julgar
        if {$n == 0 || $n > [llength $ds] || [dict exists $others $key]} {continue}
        set used 0
        if {[dict exists $fk $key]} {
            foreach v [dict get $fk $key] {
                set c $PW($ext,$v)
                if {[lsearch -sorted $mine $v] >= 0} {incr c -1}
                if {$c > 0} {set used 1; break}
            }
        }
        if {$used} {continue}
        foreach d $ds {
            lassign $d raw a
            set L [lsearch -bisect -integer $starts $a]
            set col [expr {$a - [lindex $starts $L]}]
            incr L
            lappend out [list $key $L.$col $L.[expr {$col + [string length $raw]}]]
        }
    }
    return [lsort -dictionary -index 1 $out]
}

proc qc::unusedUpdate {} {
    variable ed
    variable cfg
    if {$ed eq "" || ![winfo exists $ed]} {return}
    ::qc::_edw tag remove unused 1.0 end
    if {!$cfg(unused)} {return}
    foreach d [unusedFind $ed] {
        ::qc::_edw tag add unused {*}[lrange $d 1 2]
    }
}

# Menu com as definições não usadas do arquivo; escolher uma leva até ela.
proc qc::unusedList {} {
    variable ed
    set ds [unusedFind $ed]
    if {![llength $ds]} {
        set ::qc::status "Nenhuma definição não usada neste arquivo"
        return
    }
    set m .unusedpop
    destroy $m
    menu $m -tearoff 0
    set k 0
    foreach d $ds {
        if {[incr k] > 60} {
            $m add command -label "… mais [expr {[llength $ds] - 60}]" -state disabled
            break
        }
        lassign $d name a
        $m add command -label [format "%5d   %s" [lindex [split $a .] 0] $name] \
            -command [list qc::todoGo $a]
    }
    set ::qc::status "[llength $ds] definição(ões) não usada(s)"
    set bb [$ed bbox insert]
    if {![llength $bb]} {set bb {0 0 0 0}}
    tk_popup $m [expr {[winfo rootx $ed] + [lindex $bb 0]}] \
        [expr {[winfo rooty $ed] + [lindex $bb 1] + [lindex $bb 3]}]
}

proc qc::gotoDef {d} {
    lassign $d f w name line col
    navPush
    if {$w ne "" && [winfo exists $w]} {
        activateTab $w
    } else {
        openFile $f 1
        if {$::qc::file ne $f} {return}
    }
    gotoLine $line $col
    set ::qc::status "$name — [defLabel $d]   (Alt+← volta)"
}

proc qc::navPush {} {
    variable navStack
    variable ed
    lappend navStack [list $::qc::file $ed [$ed index insert]]
    set navStack [lrange $navStack end-49 end]
}

# Alt+←: volta para onde estava antes do último F12.
proc qc::navBack {} {
    variable navStack
    if {![llength $navStack]} {
        set ::qc::status "Nada para voltar"
        return
    }
    lassign [lindex $navStack end] f w idx
    set navStack [lrange $navStack 0 end-1]
    set w [edResolve $w]
    # a aba de pré-visualização pode já mostrar outro arquivo
    if {[winfo exists $w] && $w in $::qc::tabs && $::qc::TB($w,file) eq $f} {
        activateTab $w
    } elseif {$f ne ""} {
        openFile $f 1
        if {$::qc::file ne $f} {return}
    } else {
        return
    }
    $::qc::ed mark set insert $idx
    $::qc::ed tag remove sel 1.0 end
    $::qc::ed see insert
    focus $::qc::ed
}

# Botão direito: leva o cursor ao clique (se não for dentro da seleção).
proc qc::edPopup {w x y X Y} {
    focus $w
    set i [$w index @$x,$y]
    set sel [$w tag ranges sel]
    if {![llength $sel] || [$w compare $i < sel.first] || [$w compare $i > sel.last]} {
        $w tag remove sel 1.0 end
        $w mark set insert $i
    }
    tk_popup .edpop $X $Y
}

# --- dica -----------------------------------------------------------------

proc qc::tipHide {} {
    variable tipAfter
    variable tipKey ""
    after cancel $tipAfter
    catch {destroy .tip}
}

# Palavra sob o mouse ({} se o ponteiro não está sobre texto).
proc qc::wordUnderMouse {w x y} {
    if {$w ne $::qc::ed} {return {}}
    set wd [wordAt @$x,$y 0]
    if {![llength $wd]} {return {}}
    # fora do texto (depois do fim da linha) o índice "@x,y" cai no fim
    set bb [$w bbox [lindex $wd 1]]
    if {![llength $bb] || $y < [lindex $bb 1] || $y > [lindex $bb 1] + [lindex $bb 3]} {
        return {}
    }
    return $wd
}

# Definições de uma palavra do editor, fora a própria; {} para palavras-chave,
# variáveis, strings e comentários.
proc qc::defsForWord {wd} {
    lassign $wd name a
    if {[inLiteral $a]} {return {}}
    foreach t [$::qc::ed tag names $a] {if {$t in {keyword var}} {return {}}}
    return [defsElsewhere [findDefs $name $a] $a]
}

proc qc::hoverSched {w x y {state 0}} {
    variable tipAfter
    variable tipKey
    if {$state & 4} {linkUpdate $w $x $y} else {linkClear}
    # linha marcada pelo linter/execução: mostra as mensagens dela
    if {$w eq $::qc::ed} {
        set i [$w index @$x,$y]
        set dl [$w dlineinfo $i]
        if {[llength $dl] && $y >= [lindex $dl 1] && $y < [lindex $dl 1] + [lindex $dl 3]} {
            set msgs [lineMsgsAt $w $i]
            if {[llength $msgs]} {
                set key [list msg [$w index "$i linestart"]]
                if {$key eq $tipKey && [winfo exists .tip]} {return}
                after cancel $tipAfter
                catch {destroy .tip}
                set tipKey ""
                # tclint-disable-next-line command-args
                set tipAfter [after 350 [list qc::tipShowMsgs $w $key $msgs $x $i]]
                return
            }
        }
        if {[lindex $tipKey 0] eq "msg"} {tipHide}
    }
    if {!$::qc::cfg(hoverdef) || $w ne $::qc::ed} {return}
    after cancel $tipAfter
    set wd [wordUnderMouse $w $x $y]
    set key [lrange $wd 0 1]
    if {$key eq $tipKey && [winfo exists .tip]} {return}
    catch {destroy .tip}
    set tipKey ""
    if {![llength $wd]} {return}
    # tclint-disable-next-line command-args
    set tipAfter [after 450 [list qc::tipShow $w $wd $x $y]]
}

# --- Ctrl+clique ----------------------------------------------------------

proc qc::linkUpdate {w x y} {
    variable linkKey
    set wd [wordUnderMouse $w $x $y]
    set key [lrange $wd 0 1]
    if {$key eq $linkKey} {return}
    linkClear
    if {![llength $wd] || ![llength [defsWithSource [defsForWord $wd]]]} {return}
    set linkKey $key
    $w tag add deflink [lindex $wd 1] [lindex $wd 2]
    $w configure -cursor hand2
}

proc qc::linkClear {} {
    variable linkKey
    if {$linkKey eq ""} {return}
    set linkKey ""
    foreach w $::qc::tabs {
        $w tag remove deflink 1.0 end
        $w configure -cursor xterm
    }
}

# Ctrl apertado com o mouse já parado sobre o editor.
proc qc::linkAtPointer {w} {
    lassign [winfo pointerxy $w] px py
    if {[winfo containing $px $py] ne $w} {return}
    linkUpdate $w [expr {$px - [winfo rootx $w]}] [expr {$py - [winfo rooty $w]}]
}

proc qc::ctrlClick {w x y} {
    tipHide
    set wd [wordUnderMouse $w $x $y]
    if {[llength $wd] && [llength [defsWithSource [defsForWord $wd]]]} {
        linkClear
        goToDefinition @$x,$y
    } else {
        addCaretAt $x $y
    }
}

proc qc::tipShow {w wd x y} {
    variable C
    variable tipKey
    if {$w ne $::qc::ed || ![winfo exists $w]} {return}
    lassign $wd name a
    set defs [defsForWord $wd]
    if {![llength $defs]} {return}
    set tipKey [lrange $wd 0 1]

    set t .tip
    toplevel $t -background #555555
    wm withdraw $t
    wm overrideredirect $t 1
    catch {wm attributes $t -type tooltip}
    text $t.t -background $C(ui) -foreground $C(edfg) -font QcMono -bd 0 \
        -highlightthickness 0 -padx 8 -pady 6 -wrap none -cursor arrow
    pack $t.t -padx 1 -pady 1
    $t.t tag configure loc -foreground #8a8a8a -font TkDefaultFont
    $t.t tag configure doc -foreground [lindex [dict get $::qc::S comment] 0] -font QcMonoI
    $t.t tag configure sig -foreground $C(edfg)
    set n 0
    foreach d $defs {
        # até 3 definições, parando antes se a dica já estiver grande
        if {$n >= 3 || ($n > 0 && [$t.t count -lines 1.0 end] > 18)} {break}
        incr n
        lassign $d f - - line - sig doc post
        if {$n > 1} {$t.t insert end \n}
        $t.t insert end "[defLabel $d]\n" loc
        foreach dl $doc {
            if {[string length $dl] > 120} {set dl "[string range $dl 0 118]…"}
            $t.t insert end "$dl\n" doc
        }
        foreach sl [split $sig \n] {
            if {[string length $sl] > 120} {set sl "[string range $sl 0 118]…"}
            $t.t insert end "$sl\n" sig
        }
        foreach dl $post {$t.t insert end "$dl\n" doc}
    }
    if {[llength $defs] > $n} {
        $t.t insert end "+[expr {[llength $defs] - $n}] outras (F12 para escolher)\n" loc
    }
    # hook tipExtra: linhas a mais para a 1ª definição (ex.: métodos de um
    # tipo), pares {tag texto} com tag loc, doc ou sig
    set h [hook tipExtra]
    if {$h ne "" && ![catch {$h [lindex $defs 0]} extra]} {
        foreach {tg tx} $extra {
            if {[string length $tx] > 120} {set tx "[string range $tx 0 118]…"}
            $t.t insert end "$tx\n" $tg
        }
    }
    if {"unused" in [::qc::_edw tag names $a]} {
        $t.t insert end "Não usada (nem neste arquivo, nem nas abas e na pasta)\n" loc
    }
    $t.t delete end-1c
    set wmax 10
    foreach ln [split [$t.t get 1.0 end-1c] \n] {
        set wmax [expr {max($wmax, min(120, [string length $ln]))}]
    }
    $t.t configure -width $wmax -height [lindex [split [$t.t index end-1c] .] 0] \
        -state disabled
    tipPlace $w $t $x $a
}

# Área onde as dicas cabem: a janela principal (o Tk não sabe dos monitores;
# com dois monitores, "a tela" é o retângulo que contém os dois, com cantos
# que nenhum monitor mostra), recortada pela tela. {x0 y0 x1 y1}
proc qc::tipArea {w} {
    set top [winfo toplevel $w]
    set x0 [expr {max(0, [winfo rootx $top])}]
    set y0 [expr {max(0, [winfo rooty $top])}]
    set x1 [expr {min([winfo screenwidth $top], [winfo rootx $top] + [winfo width $top])}]
    set y1 [expr {min([winfo screenheight $top], [winfo rooty $top] + [winfo height $top])}]
    if {$x1 - $x0 < 200 || $y1 - $y0 < 150} {
        return [list 0 0 [winfo screenwidth $top] [winfo screenheight $top]]
    }
    return [list $x0 $y0 $x1 $y1]
}

# Posiciona a dica t abaixo da linha do índice a (acima, se não couber).
# A altura fica limitada a metade da janela e a largura à janela.
proc qc::tipPlace {w t x a} {
    set bb [$w bbox $a]
    if {![llength $bb]} {set bb [lrange [$w dlineinfo $a] 0 3]}
    lassign [tipArea $w] x0 y0 x1 y1
    set rx [expr {[winfo rootx $w] + $x + 4}]
    set top [expr {[winfo rooty $w] + [lindex $bb 1]}]
    set bot [expr {$top + [lindex $bb 3]}]
    set ry [expr {$bot + 4}]
    set lh [font metrics [$t.t cget -font] -linespace]
    set maxl [expr {max(5, int(($y1 - $y0) / 2 / $lh))}]
    if {[$t.t cget -height] > $maxl} {
        $t.t configure -height $maxl
        $t.t see 1.0
    }
    set cw [font measure [$t.t cget -font] 0]
    set maxc [expr {max(20, ($x1 - $x0 - 40) / $cw)}]
    if {[$t.t cget -width] > $maxc} {$t.t configure -width $maxc}
    update idletasks
    set tw [winfo reqwidth $t]
    set th [winfo reqheight $t]
    if {$rx + $tw > $x1} {set rx [expr {max($x0, $x1 - $tw)}]}
    if {$ry + $th > $y1} {
        # acima da linha, se couber; senão do lado com mais espaço, com a
        # altura reduzida ao que couber ali (o texto começa no topo)
        if {$top - $th - 4 >= $y0} {
            set ry [expr {$top - $th - 4}]
        } else {
            set below [expr {$y1 - $bot - 4}]
            set above [expr {$top - 4 - $y0}]
            set room [expr {max($below, $above)}]
            set pad [expr {$th - [$t.t cget -height] * $lh}]
            set n [expr {max(3, ($room - $pad) / $lh)}]
            if {$n < [$t.t cget -height]} {
                $t.t configure -height $n
                $t.t see 1.0
                update idletasks
                set th [winfo reqheight $t]
            }
            set ry [expr {$below >= $above ? $bot + 4 : max($y0, $top - $th - 4)}]
        }
    }
    wm geometry $t +$rx+$ry
    wm deiconify $t
    raise $t
}

# ---------------------------------------------------------------------------
# Vários cursores (Ctrl+D / Alt+F3 / Ctrl+clique)
# ---------------------------------------------------------------------------
# O cursor principal é o próprio insert/sel do Text. Cada cursor extra é um
# par de marcas qcm<id>a / qcm<id>b (início/fim da seleção dele). Uma edição
# é aplicada a cada cursor em sequência: o cursor vira temporariamente o
# insert/sel, o comando de edição normal roda e o resultado volta às marcas.

# Marca a = âncora da seleção, b = posição do cursor (b pode vir antes de a).
proc qc::regSave {id} {
    set i [::qc::_edw index insert]
    set anchor $i
    if {[llength [::qc::_edw tag ranges sel]]} {
        set f [::qc::_edw index sel.first]
        set anchor $f
        if {$i eq $f} {set anchor [::qc::_edw index sel.last]}
    }
    regSet $id $anchor $i
}

proc qc::regSet {id anchor caret} {
    ::qc::_edw mark set qcm${id}a $anchor
    ::qc::_edw mark set qcm${id}b $caret
    # seleção: o texto inserido nas bordas (por cursores vizinhos) fica fora
    if {[::qc::_edw compare $anchor == $caret]} {
        lassign {left left} ga gb
    } elseif {[::qc::_edw compare $anchor < $caret]} {
        lassign {right left} ga gb
    } else {
        lassign {left right} ga gb
    }
    ::qc::_edw mark gravity qcm${id}a $ga
    ::qc::_edw mark gravity qcm${id}b $gb
}

# Início e fim (em ordem) da seleção do cursor.
proc qc::regGet {id} {
    set a [::qc::_edw index qcm${id}a]
    set b [::qc::_edw index qcm${id}b]
    if {[::qc::_edw compare $a > $b]} {return [list $b $a]}
    return [list $a $b]
}

proc qc::regCaret {id} {
    return [::qc::_edw index qcm${id}b]
}

proc qc::regLoad {id} {
    lassign [regGet $id] a b
    ::qc::_edw tag remove sel 1.0 end
    if {[::qc::_edw compare $a < $b]} {::qc::_edw tag add sel $a $b}
    $::qc::ed mark set insert [regCaret $id]
}

proc qc::multiApply {script} {
    variable ed
    variable mcur
    variable mapplying
    regSave p
    set mapplying 1
    try {
        atomic {
            foreach id [concat $mcur p] {
                regLoad $id
                set ::qc::mid $id
                uplevel #0 $script
                regSave $id
            }
        }
    } finally {
        set mapplying 0
        regLoad p
        ::qc::_edw mark unset qcmpa qcmpb
    }
    # cursores que acabaram na mesma posição viram um só
    set seen [list [regKey [::qc::_edw index insert] [::qc::_edw index insert]]]
    if {[llength [::qc::_edw tag ranges sel]]} {
        lappend seen [regKey [::qc::_edw index sel.first] [::qc::_edw index sel.last]]
    }
    set keep {}
    foreach id $mcur {
        set key [regKey {*}[regGet $id]]
        if {$key in $seen} {
            ::qc::_edw mark unset qcm${id}a qcm${id}b
        } else {
            lappend seen $key
            lappend keep $id
        }
    }
    set mcur $keep
    multiRedraw
    $ed see insert
}

proc qc::regKey {a b} {return "$a $b"}

# Ids dos cursores (os extras e "p", o principal) na ordem do texto.
proc qc::multiOrder {} {
    variable mcur
    regSave p
    set l {}
    foreach id [concat $mcur p] {lappend l [list [lindex [regGet $id] 0] $id]}
    ::qc::_edw mark unset qcmpa qcmpb
    return [lmap x [lsort -dictionary -index 0 $l] {lindex $x 1}]
}

# Ctrl+C / Ctrl+X com vários cursores: o texto selecionado de cada um, uma
# linha por cursor (na ordem do texto); recortar apaga em todos.
proc qc::multiCopy {cut} {
    variable mcur
    regSave p
    set rs {}
    foreach id [concat $mcur p] {lappend rs [regGet $id]}
    ::qc::_edw mark unset qcmpa qcmpb
    set parts {}
    set any 0
    foreach r [lsort -dictionary -index 0 $rs] {
        lassign $r a b
        lappend parts [::qc::_edw get $a $b]
        if {[::qc::_edw compare $a < $b]} {set any 1}
    }
    if {!$any} {return}
    clipboard clear
    clipboard append [join $parts \n]
    if {$cut} {multiApply {catch {$::qc::ed delete sel.first sel.last}}}
}

proc qc::multiRedraw {} {
    variable mcur
    ::qc::_edw tag remove msel 1.0 end
    foreach id $mcur {
        lassign [regGet $id] a b
        if {[::qc::_edw compare $a < $b]} {::qc::_edw tag add msel $a $b}
    }
    ::qc::_edw tag raise msel
    drawCarets
}

# Os cursores extras são frames finos posicionados sobre o Text.
proc qc::drawCarets {} {
    variable ed
    variable mcur
    variable C
    set i 0
    foreach id $mcur {
        set bb [::qc::_edw bbox qcm${id}b]
        if {$bb eq ""} {continue}
        lassign $bb x y - h
        set w $ed.mc$i
        if {![winfo exists $w]} {
            frame $w -background $C(caret) -width 2 -bd 0 -cursor xterm
        }
        # o Tk desenha o próprio cursor centrado na borda do caractere
        place $w -x [expr {$x - 1}] -y $y -width 2 -height $h -bordermode outside
        incr i
    }
    while {[winfo exists $ed.mc$i]} {
        place forget $ed.mc$i
        incr i
    }
}

proc qc::multiClear {} {
    variable mcur
    variable mlast ""
    if {![llength $mcur]} {return}
    foreach id $mcur {::qc::_edw mark unset qcm${id}a qcm${id}b}
    set mcur {}
    ::qc::_edw tag remove msel 1.0 end
    drawCarets
}

proc qc::multiAdd {a b} {
    variable mcur
    variable mseq
    set id [incr mseq]
    regSet $id $a $b
    lappend mcur $id
    return $id
}

# Tecla com vários cursores ativos (bindtag QcMulti, antes das demais).
proc qc::multiKey {K A s} {
    variable mcur
    if {![llength $mcur]} {return}
    if {
        [string match *_L $K] || [string match *_R $K]
        || $K in {Caps_Lock Num_Lock ISO_Level3_Shift Mode_switch Multi_key}
    } {return}
    if {($s & 0x0C) == 4 && $K in {Left Right}} {
        # Ctrl+←/→ (com Shift, seleciona): palavra a palavra, em cada cursor
        multiApply [list qc::moveCaret Word$K [expr {$s & 1}]]
        return -code break
    }
    if {$s & 0x0C} {
        # Ctrl+C/X copiam/recortam de todos (uma linha por cursor)
        if {($s & 0x0C) == 4 && [string tolower $K] in {c x}} {
            multiCopy [expr {[string tolower $K] eq "x"}]
            return -code break
        }
        # Ctrl+D continua adicionando, Ctrl+V cola em todos (via qc::paste),
        # Ctrl+S/R não mexem no texto; o resto volta a um cursor só
        if {
            !($s & 4 && [string tolower $K] in {d v s r})
            && !($s & 8 && $K in {Up Down})
        } {multiClear}
        return
    }
    set shift [expr {$s & 1}]
    switch -- $K {
        Escape {multiClear; return -code break}
        BackSpace {multiApply qc::backspace}
        Delete - KP_Delete {multiApply qc::deleteFwd}
        Return - KP_Enter {multiApply qc::newline}
        Tab {multiApply {qc::indent 1}}
        Left - Right - Home - End - Up - Down {
            multiApply [list qc::moveCaret $K $shift]
        }
        default {
            if {$A ne "" && [string is print $A]} {
                multiApply [list qc::typeChar $A]
            } else {
                # PageUp/PageDown voltam a um cursor; teclas mortas (acentos)
                # e outras sem caractere são ignoradas
                if {$K in {Prior Next}} {multiClear}
                return
            }
        }
    }
    return -code break
}

# Move o cursor; com shift, estende a seleção a partir da âncora.
proc qc::moveCaret {k {shift 0}} {
    variable ed
    set hasSel [llength [::qc::_edw tag ranges sel]]
    set ins [$ed index insert]
    if {$hasSel && !$shift && $k eq "Left"} {
        set to sel.first
    } elseif {$hasSel && !$shift && $k eq "Right"} {
        # linha(s) inteira(s) selecionada(s): fim da última linha, não o
        # começo da seguinte
        set to sel.last
        if {
            [$ed compare sel.last == "sel.last linestart"]
            && [$ed compare sel.first < sel.last]
        } {set to "sel.last -1c"}
    } elseif {$k eq "WordLeft"} {
        set to [tk::TextPrevPos $ed insert [prevWordFn]]
    } elseif {$k eq "WordRight"} {
        set to [nextWordPos $ed insert $shift]
    } else {
        set to [dict get {
            Left "insert -1c" Right "insert +1c" Home "insert linestart"
            End "insert lineend" Up "insert -1 line" Down "insert +1 line"
        } $k]
        if {$k eq "Home"} {set to [smartHome]}
    }
    set to [$ed index $to]
    if {[$ed compare $to > end-1c]} {set to [$ed index end-1c]}
    # palavra a palavra (vários cursores): não sai da linha, para no
    # fim/início dela; assim cada cursor continua na sua linha
    if {$k in {WordLeft WordRight} && [$ed compare "$to linestart" != "$ins linestart"]} {
        set to [$ed index [expr {$k eq "WordRight" ? "$ins lineend" : "$ins linestart"}]]
    }
    set anchor $ins
    if {$hasSel} {
        set f [$ed index sel.first]
        set anchor $f
        if {$ins eq $f} {set anchor [$ed index sel.last]}
    }
    ::qc::_edw tag remove sel 1.0 end
    if {$shift && [$ed compare $anchor != $to]} {
        if {[$ed compare $anchor < $to]} {
            ::qc::_edw tag add sel $anchor $to
        } else {
            ::qc::_edw tag add sel $to $anchor
        }
    }
    $ed mark set insert $to
}

# Destino do Ctrl+→ (com sel, Ctrl+Shift+→): como no Tk, mas se ele cair em
# outra linha (Tk 9 vai ao início da próxima palavra) e ainda houver uma
# palavra adiante nesta linha, para no fim dela; do fim da linha segue o Tk.
proc qc::nextWordPos {w idx {sel 0}} {
    set idx [$w index $idx]
    # sem expr: ele devolveria um índice como "1.10" convertido em 1.1
    if {$sel && [info commands ::tk::TextSelectNextWord] ne ""} {
        set to [$w index [tk::TextSelectNextWord $w $idx]]
    } else {
        set to [$w index [tk::TextNextWord $w $idx]]
    }
    if {[$w compare "$to linestart" != "$idx linestart"]} {
        # tcl_endOfWord: o tk::endOfWord do Tk 9 inclui pontuação, ex. "bar)"
        set e [$w index [tk::TextNextPos $w $idx tcl_endOfWord]]
        if {[$w compare "$e linestart" == "$idx linestart"] && [$w compare $e > $idx]} {
            set to $e
        }
    }
    return $to
}

# Início da palavra anterior: tk::startOfPreviousWord (Tk 9) ou a do Tcl.
proc qc::prevWordFn {} {
    if {[info commands ::tk::startOfPreviousWord] ne ""} {return tk::startOfPreviousWord}
    return tcl_startOfPreviousWord
}

# Home "inteligente": vai ao primeiro caractere não branco da linha; se o
# cursor já estiver lá, vai ao início da linha.
proc qc::smartHome {} {
    variable ed
    set ls [$ed index "insert linestart"]
    set line [$ed get $ls "insert lineend"]
    regexp -indices {^[ \t]*} $line m
    set first [$ed index "$ls +[expr {[lindex $m 1] + 1}]c"]
    if {[$ed compare insert == $first]} {return $ls}
    return $first
}

# ←/→ sem Shift com texto selecionado: cursor no início/fim da seleção.
proc qc::selJump {k state} {
    if {$state & 0x0D || ![llength [::qc::_edw tag ranges sel]]} {return 0}
    moveCaret $k
    $::qc::ed see insert
    return 1
}

# Ctrl+D: sem seleção, seleciona a palavra no cursor; com seleção, adiciona
# um cursor na próxima ocorrência do texto selecionado (dando a volta no
# fim do arquivo). Devolve 1 se selecionou algo novo.
proc qc::selectNext {{redraw 1}} {
    variable ed
    variable mcur
    variable mlast
    variable mword
    if {![llength [::qc::_edw tag ranges sel]]} {
        if {[llength $mcur]} {
            # vários cursores sem seleção: seleciona a palavra em cada um
            multiApply qc::selectWord
            return 0
        }
        if {![selectWord]} {return 0}
        set mword [list [$ed index sel.first] [$ed index sel.last]]
        return 1
    }
    set sa [$ed index sel.first]
    set sb [$ed index sel.last]
    if {![llength $mcur]} {
        set mlast ""
        if {$mword ne [list $sa $sb]} {set mword ""}
    }
    set text [$ed get $sa $sb]
    set len [string length $text]
    # (não usar expr aqui: ele transformaria o índice "2.10" no número 2.1)
    set start $sb
    if {$mlast ne "" && $mlast in $mcur} {set start [lindex [regGet $mlast] 1]}
    set taken [list $sa]
    foreach id $mcur {lappend taken [lindex [regGet $id] 0]}
    for {set n 0} {$n < 100000} {incr n} {
        set pos [::qc::_edw search -exact -forwards -- $text $start]
        if {$pos eq ""} {return 0}
        set end [::qc::_edw index "$pos +${len}c"]
        if {$pos in $taken} {
            set ::qc::status "Todas as ocorrências já estão selecionadas ([expr {[llength $mcur] + 1}])"
            return 0
        }
        set start $end
        if {$mword ne ""} {
            set before [expr {[$ed compare $pos == 1.0] ? "" : [$ed get "$pos -1c"]}]
            if {[regexp {\w} $before] || [regexp {\w} [$ed get $end]]} {continue}
        }
        break
    }
    set mlast [multiAdd $pos $end]
    if {$redraw} {
        multiRedraw
        $ed see $pos
        set ::qc::status "[expr {[llength $mcur] + 1}] seleções"
    }
    return 1
}

# Seleciona a palavra no cursor (ou logo antes dele); 0 se não houver.
proc qc::selectWord {} {
    variable ed
    set i insert
    if {![regexp {\w} [$ed get insert]]} {
        if {[$ed compare insert == 1.0] || ![regexp {\w} [$ed get "insert -1c"]]} {return 0}
        set i "insert -1c"
    }
    set a [$ed index "$i wordstart"]
    set b [$ed index "$i wordend"]
    ::qc::_edw tag remove sel 1.0 end
    ::qc::_edw tag add sel $a $b
    $ed mark set insert $b
    return 1
}

# Alt+F3: seleciona todas as ocorrências de uma vez.
proc qc::selectAllOcc {} {
    variable ed
    if {![llength [::qc::_edw tag ranges sel]] && ![selectNext]} {return}
    while {[selectNext 0]} {}
    multiRedraw
    set ::qc::status "[expr {[llength $::qc::mcur] + 1}] seleções"
}

# Shift+Alt+↑/↓: adiciona um cursor na linha acima do cursor mais alto (ou
# abaixo do mais baixo), na coluna do cursor original.
proc qc::addCaretLine {dir} {
    variable ed
    variable mcur
    variable mcol
    if {![llength $mcur]} {set mcol [lindex [split [$ed index insert] .] 1]}
    set lines [list [lindex [split [$ed index insert] .] 0]]
    foreach id $mcur {lappend lines [lindex [split [regCaret $id] .] 0]}
    set l [expr {$dir < 0 ? [tcl::mathfunc::min {*}$lines] - 1 : [tcl::mathfunc::max {*}$lines] + 1}]
    set last [lindex [split [$ed index end-1c] .] 0]
    if {$l < 1 || $l > $last} {return}
    set len [lindex [split [$ed index "$l.0 lineend"] .] 1]
    set i $l.[expr {min($mcol, $len)}]
    multiAdd $i $i
    multiRedraw
    $ed see $i
    set ::qc::status "[expr {[llength $mcur] + 1}] cursores"
}

# Ctrl+clique (fora de um nome com definição) ou Alt+clique: adiciona um
# cursor (o principal continua onde estava).
proc qc::addCaretAt {x y} {
    variable ed
    focus $ed
    set i [$ed index @$x,$y]
    multiAdd $i $i
    multiRedraw
}

# Comenta com o prefixo da linguagem; se ela só tiver comentário de bloco
# (commentEnd, ex.: OCaml), cada linha vira "(* ... *)".
proc qc::toggleComment {} {
    variable ed
    set c [lget comment]
    set ce [lget commentEnd]
    set q [reQuote $c]
    set qe [expr {$ce eq "" ? "" : " ?[reQuote $ce]\\s*$"}]
    lassign [selLines] a z
    set all 1
    for {set l $a} {$l <= $z} {incr l} {
        set line [$ed get $l.0 "$l.0 lineend"]
        if {[string trim $line] ne "" && ![regexp "^\\s*$q.*$qe" $line]} {set all 0; break}
    }
    atomic {
        for {set l $a} {$l <= $z} {incr l} {
            set line [$ed get $l.0 "$l.0 lineend"]
            if {$all} {
                if {$ce ne "" && [regexp -indices $qe $line r]} {
                    $ed delete $l.[lindex $r 0] "$l.0 lineend"
                }
                if {[regexp -indices "^\\s*($q ?)" $line -> r]} {
                    $ed delete $l.[lindex $r 0] $l.[expr {[lindex $r 1] + 1}]
                }
            } elseif {[string trim $line] ne ""} {
                regexp {^\s*} $line ws
                if {$ce ne ""} { $ed insert "$l.0 lineend" " $ce" }
                $ed insert $l.[string length $ws] "$c "
            }
        }
    }
    if {$a == $z && ![llength [$ed tag ranges sel]]} {
        $ed mark set insert "insert +1 line"
    }
}

proc qc::zoom {d} {
    variable cfg
    if {$d == 0} {
        set cfg(fontsize) 11
    } else {
        set cfg(fontsize) [expr {max(6, min(48, $cfg(fontsize) + $d))}]
    }
    foreach f {QcMono QcMonoB QcMonoI QcMonoBI} {font configure $f -size $cfg(fontsize)}
    mdZoom
    updateTabs
    schedGutter
    set ::qc::status "Fonte: $cfg(fontsize) pt"
}

proc qc::applyWrap {} {
    variable cfg
    foreach w $::qc::tabs {
        $w configure -wrap [expr {$cfg(wrap) ? "word" : "none"}]
    }
    foreach h [concat .pw.ed [floatTops]] {
        if {$cfg(wrap)} {
            grid remove $h.sx
        } else {
            grid $h.sx
        }
    }
    schedGutter
}

# ---------------------------------------------------------------------------
# Localizar / substituir / ir para linha
# ---------------------------------------------------------------------------

proc qc::showFind {replace} {
    variable ed
    variable find
    grid [fb]
    if {[llength [$ed tag ranges sel]]} {
        set s [$ed get sel.first sel.last]
        if {[string first \n $s] < 0} {set find(pat) $s}
    }
    set e [fb].[expr {$replace ? "rep" : "pat"}]
    if {$replace && $find(pat) eq ""} {set e [fb].pat}
    focus $e
    $e selection range 0 end
    markAll
}

proc qc::hideFind {} {
    grid remove [fb]
    $::qc::ed tag remove found 1.0 end
    focus $::qc::ed
}

proc qc::searchOpts {} {
    variable find
    set o {}
    if {!$find(case)} {lappend o -nocase}
    if {$find(regex)} {lappend o -regexp}
    return $o
}

proc qc::markAll {} {
    variable ed
    variable find
    ::qc::_edw tag remove found 1.0 end
    [fb].pat configure -style TEntry
    set find(info) ""
    if {$find(pat) eq "" || ![winfo ismapped [fb]]} {return}
    set cnt {}
    if {[catch {::qc::_edw search {*}[searchOpts] -all -count cnt -- $find(pat) 1.0 end} hits]} {
        set find(info) "regex inválida"
        [fb].pat configure -style NotFound.TEntry
        return
    }
    set r {}
    foreach h $hits n $cnt {
        if {$n > 0} {lappend r $h "$h +${n}c"}
    }
    if {[llength $r]} {::qc::_edw tag add found {*}$r}
    set find(info) "[llength $hits] ocorrência(s)"
    if {![llength $hits]} {[fb].pat configure -style NotFound.TEntry}
}

proc qc::findNext {fwd} {
    variable ed
    variable find
    if {$find(pat) eq ""} {showFind 0; return}
    if {$fwd} {
        set start [expr {[llength [$ed tag ranges sel]] ? "sel.last" : "insert"}]
        set dir -forwards
    } else {
        set start [expr {[llength [$ed tag ranges sel]] ? "sel.first" : "insert"}]
        set dir -backwards
    }
    if {[catch {::qc::_edw search $dir {*}[searchOpts] -count n -- $find(pat) $start} idx]} {return}
    if {$idx eq ""} {
        set ::qc::status "Não encontrado: $find(pat)"
        return
    }
    $ed tag remove sel 1.0 end
    $ed tag add sel $idx "$idx +${n}c"
    $ed mark set insert [expr {$fwd ? "$idx +${n}c" : $idx}]
    $ed see $idx
    set ::qc::status ""
}

proc qc::replaceText {matched} {
    variable find
    if {!$find(regex)} {return $find(rep)}
    set o {}
    if {!$find(case)} {lappend o -nocase}
    regsub {*}$o -- $find(pat) $matched $find(rep) out
    return $out
}

proc qc::replaceOne {} {
    variable ed
    variable find
    if {[llength [$ed tag ranges sel]]} {
        set s [$ed get sel.first sel.last]
        set o [searchOpts]
        if {
            [catch {::qc::_edw search {*}$o -count n -- $find(pat) sel.first sel.last} idx] == 0
            && $idx ne "" && [$ed compare $idx == sel.first] && $n == [string length $s]
        } {
            set a [$ed index sel.first]
            atomic {
                $ed delete sel.first sel.last
                $ed insert $a [replaceText $s]
            }
        }
    }
    findNext 1
    markAll
}

proc qc::replaceAll {} {
    variable ed
    variable find
    if {$find(pat) eq ""} {return}
    set cnt {}
    if {[catch {::qc::_edw search {*}[searchOpts] -all -count cnt -- $find(pat) 1.0 end} hits]} {return}
    atomic {
        set k 0
        foreach h [lreverse $hits] n [lreverse $cnt] {
            if {$n == 0} continue
            set s [$ed get $h "$h +${n}c"]
            $ed delete $h "$h +${n}c"
            $ed insert $h [replaceText $s]
            incr k
        }
    }
    set ::qc::status "$k substituição(ões)"
    markAll
}

proc qc::gotoDialog {} {
    set w .goto
    if {[winfo exists $w]} {raise $w; focus $w.e; return}
    toplevel $w -background $::qc::C(ui)
    wm title $w "Ir para linha"
    wm transient $w .
    wm resizable $w 0 0
    ttk::frame $w.f -padding 10
    ttk::label $w.f.l -text "Linha:"
    ttk::entry $w.e -width 10 -textvariable ::qc::gotoLine
    ttk::button $w.f.ok -text OK -command qc::gotoApply
    pack $w.f -fill both
    pack $w.f.l -in $w.f -side left
    pack $w.e -in $w.f -side left -padx 6
    pack $w.f.ok -side left
    bind $w <Return> qc::gotoApply
    bind $w <Escape> [list destroy $w]
    set ::qc::gotoLine [lindex [split [$::qc::ed index insert] .] 0]
    wm geometry $w +[expr {[winfo rootx .] + 200}]+[expr {[winfo rooty .] + 120}]
    focus $w.e
    $w.e selection range 0 end
}

proc qc::gotoApply {} {
    if {[string is integer -strict $::qc::gotoLine]} {
        gotoLine $::qc::gotoLine
    }
    destroy .goto
}

proc qc::gotoLine {n {col 0}} {
    variable ed
    $ed mark set insert $n.$col
    $ed tag remove sel 1.0 end
    $ed see insert
    focus $ed
}

# ---------------------------------------------------------------------------
# Interpretadores (runners)
# ---------------------------------------------------------------------------

proc qc::runnerNames {{id ""}} {
    set out {}
    foreach r [lget runners $id] {lappend out [dict get $r name]}
    return $out
}

# Executável do runner: opção do usuário, variável QCONSOLE_<LANG>, hook
# findExe da linguagem ou busca no PATH pelos nomes em "exe".
proc qc::findExe {rn {id ""}} {
    if {$id eq ""} {set id $::qc::lang}
    set name [dict get $rn name]
    set user [lcfg exe.$name $id]
    if {$user ne ""} {return [list $user]}
    set ev QCONSOLE_[string toupper $id]
    if {[info exists ::env($ev)]} {return [list $::env($ev)]}
    set h [hook findExe $id]
    if {$h ne ""} {
        set p [$h $rn]
        if {$p ne ""} {return $p}
    }
    # o PATH do .tcode-env vale também para achar o executável
    return [withEnv "" {
        set p ""
        foreach n [dict get $rn exe] {
            set p [auto_execok $n]
            if {$p ne ""} {break}
        }
        set p
    }]
}

# Runner corrente: o escolhido nas opções, se disponível, ou o primeiro
# encontrado. Retorna o dicionário da linguagem mesclado com o do runner.
proc qc::currentRunner {{id ""}} {
    if {$id eq ""} {set id $::qc::lang}
    set rs [lget runners $id]
    if {![llength $rs]} {return ""}
    set want [lcfg runner $id]
    foreach r $rs {
        if {[dict get $r name] eq $want && [findExe $r $id] ne ""} {return $r}
    }
    foreach r $rs {
        if {[findExe $r $id] ne ""} {return $r}
    }
    return [lindex $rs 0]
}

# Onde o executável é procurado (para mensagens).
proc qc::runnerSearched {rn} {
    if {[dict exists $rn searchHint]} {return [dict get $rn searchHint]}
    return [join [dict get $rn exe] {, }]
}

proc qc::runnerLabel {rn} {
    return [expr {[dict exists $rn label] ? [dict get $rn label] : [dict get $rn name]}]
}

# Versão do interpretador (em segundo plano: alguns launchers demoram).
proc qc::detectVersion {} {
    variable V
    variable lang
    set rn [currentRunner]
    if {$rn eq ""} {
        set ::qc::interp [expr {
            [lget runHint] ne "" ? [lget runHint]
            : [hook run] ne "" ? "Ctrl+R: pré-visualizar" : "sem interpretador"
        }]
        return
    }
    set key $lang,[dict get $rn name]
    set exe [findExe $rn]
    if {$exe eq ""} {
        set ::qc::interp "[runnerLabel $rn] não encontrado"
        return
    }
    if {[info exists V($key)]} {showVersion; return}
    set ::qc::interp "[runnerLabel $rn] …"
    set stdin [expr {[dict exists $rn versionStdin] ? [dict get $rn versionStdin] : ""}]
    set vargs [expr {[dict exists $rn version] ? [dict get $rn version] : "--version"}]
    if {[withEnv "" {catch {open |[list {*}$exe {*}$vargs << $stdin 2>@1] r} f}]} {
        set V($key) ""
        showVersion
        return
    }
    fconfigure $f -blocking 0
    set ::qc::verBuf($f) ""
    chan event $f readable [list qc::onVersion $f $key $rn]
}

proc qc::onVersion {f key rn} {
    variable V
    append ::qc::verBuf($f) [read $f]
    if {![eof $f]} {return}
    catch {close $f}
    set out [stripAnsi $::qc::verBuf($f)]
    unset ::qc::verBuf($f)
    set re [expr {[dict exists $rn versionRe] ? [dict get $rn versionRe] : {([0-9]+\.[0-9][0-9.]*)}}]
    set V($key) [expr {[regexp -- $re $out -> v] ? $v : ""}]
    # a resposta pode chegar depois de trocar para uma aba de outra linguagem
    if {[string match "$::qc::lang,*" $key]} {showVersion}
}

proc qc::showVersion {} {
    variable V
    set rn [currentRunner]
    if {$rn eq ""} {detectVersion; return}
    set key $::qc::lang,[dict get $rn name]
    set v [expr {[info exists V($key)] ? $V($key) : ""}]
    set ::qc::interp [string trim "[runnerLabel $rn] $v"]
}

proc qc::langVersion {} {
    variable V
    set rn [currentRunner]
    if {$rn eq ""} {return ""}
    set key $::qc::lang,[dict get $rn name]
    return [expr {[info exists V($key)] ? $V($key) : ""}]
}

# ---------------------------------------------------------------------------
# Opções de execução
# ---------------------------------------------------------------------------

proc qc::optionsDialog {} {
    variable cfg
    set w .opts
    if {[winfo exists $w]} {destroy $w}
    set names [runnerNames]
    set rn [currentRunner]
    set ::qc::optTmp(runner) [expr {$rn eq "" ? "" : [dict get $rn name]}]
    set ::qc::optTmp(opts) [lcfg opts]
    set ::qc::optTmp(args) [lcfg args]
    set ::qc::optTmp(exe) [lcfg exe.$::qc::optTmp(runner)]
    toplevel $w -background $::qc::C(ui)
    wm title $w "Opções de execução — [lget name]"
    wm transient $w .
    wm resizable $w 1 0
    ttk::frame $w.f -padding 10
    ttk::label $w.f.lr -text "Interpretador:"
    ttk::combobox $w.f.r -state readonly -values $names -textvariable ::qc::optTmp(runner) -width 20
    ttk::label $w.f.lx -text "Executável:"
    ttk::entry $w.f.x -width 60 -textvariable ::qc::optTmp(exe)
    ttk::label $w.f.hx -foreground #8a8a8a -text ""
    ttk::label $w.f.lo -text "Opções do interpretador:"
    ttk::entry $w.f.o -width 60 -textvariable ::qc::optTmp(opts)
    ttk::label $w.f.ho -foreground #8a8a8a -text ""
    ttk::label $w.f.la -text "Argumentos do programa:"
    ttk::entry $w.f.a -width 60 -textvariable ::qc::optTmp(args)
    ttk::frame $w.f.b
    ttk::button $w.f.b.ok -text OK -command qc::optionsApply
    ttk::button $w.f.b.cancel -text Cancelar -command [list destroy $w]
    pack $w.f.b.cancel $w.f.b.ok -side right -padx {6 0}
    grid $w.f.lr $w.f.r -sticky w -pady 3
    grid $w.f.lx $w.f.x -sticky w -pady 3
    grid x $w.f.hx -sticky w
    grid $w.f.lo $w.f.o -sticky w -pady {10 3}
    grid x $w.f.ho -sticky w
    grid $w.f.la $w.f.a -sticky w -pady {10 3}
    grid $w.f.b - -sticky e -pady {10 0}
    grid configure $w.f.x $w.f.o $w.f.a -sticky ew
    grid columnconfigure $w.f 1 -weight 1
    pack $w.f -fill both -expand 1
    bind $w.f.r <<ComboboxSelected>> qc::optionsRunnerChanged
    optionsHints
    bind $w <Return> qc::optionsApply
    bind $w <Escape> [list destroy $w]
    wm geometry $w +[expr {[winfo rootx .] + 120}]+[expr {[winfo rooty .] + 100}]
    focus $w.f.o
}

proc qc::optionsRunner {} {
    foreach r [lget runners] {
        if {[dict get $r name] eq $::qc::optTmp(runner)} {return $r}
    }
    return ""
}

proc qc::optionsRunnerChanged {} {
    set ::qc::optTmp(exe) [lcfg exe.$::qc::optTmp(runner)]
    optionsHints
}

proc qc::optionsHints {} {
    set w .opts.f
    set rn [optionsRunner]
    if {$rn eq ""} {return}
    set saved [lcfg exe.[dict get $rn name]]
    set ::qc::cfg(exe.[dict get $rn name].$::qc::lang) ""
    set found [findExe $rn]
    set ::qc::cfg(exe.[dict get $rn name].$::qc::lang) $saved
    $w.hx configure -text [expr {
        $found eq ""
        ? "não encontrado (procurados: [runnerSearched $rn])"
        : "vazio = [join $found]"
    }]
    $w.ho configure -text [expr {[dict exists $rn optsHint] ? "ex.: [dict get $rn optsHint]" : ""}]
}

proc qc::optionsApply {} {
    variable cfg
    variable lang
    set r $::qc::optTmp(runner)
    set cfg(runner.$lang) $r
    set cfg(opts.$lang) [string trim $::qc::optTmp(opts)]
    set cfg(args.$lang) [string trim $::qc::optTmp(args)]
    set cfg(exe.$r.$lang) [string trim $::qc::optTmp(exe)]
    catch {unset ::qc::V($lang,$r)}
    destroy .opts
    saveCfg
    detectVersion
    set ::qc::status "Opções de execução atualizadas"
}

# ---------------------------------------------------------------------------
# Abas
# ---------------------------------------------------------------------------
# Cada aba tem o próprio widget text (conteúdo, desfazer, cursor, rolagem,
# destaque). Só o da aba ativa fica na tela; ::qc::ed e ::qc::_edw apontam
# para ele, e ::qc::file é o arquivo dele.

proc qc::newEditor {} {
    variable tabs
    set w .pw.ed.t[incr ::qc::tabSeq]
    edCreate $w
    array set ::qc::TB [list $w,file "" $w,lang ""]
    # a nova aba entra logo depois da ativa
    set i [lsearch -exact $tabs $::qc::ed]
    set tabs [linsert $tabs [expr {$i + 1}] $w]
    return $w
}

# Cria o widget text de um editor. Com peer, ele é um "peer" de outro (mesmo
# conteúdo, tags, marcas e histórico de desfazer): é assim que uma aba muda
# de janela, já que o Tk não move widgets entre janelas.
proc qc::edCreate {w {peer ""}} {
    variable C
    variable cfg
    set opts [list -background $C(edbg) -foreground $C(edfg) \
        -insertbackground $C(caret) -insertwidth 2 -selectbackground $C(sel) \
        -selectforeground {} -inactiveselectbackground $C(sel) \
        -font QcMono -undo 1 -maxundo 0 -autoseparators 1 \
        -wrap [expr {$cfg(wrap) ? "word" : "none"}] \
        -bd 0 -highlightthickness 0 -padx 6 -pady 4 -tabstyle wordprocessor \
        -yscrollcommand [list qc::edYscroll $w] -xscrollcommand [list qc::edXscroll $w]]
    if {$peer eq ""} {
        text $w {*}$opts
        setupEdTags $w
    } else {
        set raw ::qc::raw$peer
        $raw peer create $w {*}$opts -tabs [$raw cget -tabs]
        # cursor e rolagem são de cada peer
        $w mark set insert [$raw index insert]
        set top [$raw index @0,0]
        # tclint-disable-next-line command-args
        after idle [list catch [list $w yview $top]]
    }
    installProxy $w
    bindtags $w [list $w QcHover QcComp QcMulti QcKeys QcEdit Text [winfo toplevel $w] all]
    bind $w <Configure> [list qc::edConfigure $w]
    bind $w <<Modified>> [list qc::onModified $w]
    bind $w <FocusIn> [list qc::edFocus $w]
    # tecla/clique num editor que não é o ativo (o foco do sistema pode estar
    # em outra janela): ele passa a ser o ativo antes de tratar o evento
    bind $w <KeyPress> {qc::edSync %W}
    bind $w <ButtonPress> {qc::edSync %W}
}

proc qc::edSync {w} {
    if {$w ne $::qc::ed && $w in $::qc::tabs} {activateTab $w}
}

# Clique/foco num editor de outra janela: ele passa a ser o ativo.
proc qc::edFocus {w} {
    # só se o foco ainda estiver nele (eventos atrasados não roubam o foco)
    if {$w ne $::qc::ed && $w in $::qc::tabs && [focus] eq $w} {activateTab $w}
}

proc qc::onModified {w} {
    if {[$w edit modified]} {set ::qc::TB($w,preview) 0}
    if {$w eq $::qc::ed} {updateTitle} else {drawTabs; floatTitle $w}
}

proc qc::dockedTabs {} {
    lmap w $::qc::tabs {
        if {[winfo parent $w] ne ".pw.ed"} continue
        set w
    }
}

proc qc::floatTops {} {
    lmap w $::qc::tabs {
        if {[winfo parent $w] eq ".pw.ed"} continue
        winfo parent $w
    }
}

# Traz para a frente a janela do editor (se o foco estiver em outra).
proc qc::edRaise {w} {
    set top [winfo toplevel $w]
    set f [focus]
    if {$f eq "" || [winfo toplevel $f] ne $top} {
        if {[wm state $top] eq "iconic"} {wm deiconify $top}
        raise $top
        # outra janela: o foco do sistema precisa ir junto
        if {[winfo ismapped $top]} {
            # recém-colocado no grid: precisa estar mapeado para o Tk
            # lembrar dele como o foco da janela
            if {![winfo ismapped $w]} {update idletasks}
            catch {focus -force $w}
        }
    }
}

# Com quiet, não traz a janela para a frente nem põe o foco no editor (a
# prévia da busca em arquivos muda de arquivo com o foco na lista).
proc qc::activateTab {w {quiet 0}} {
    variable ed
    variable TB
    variable lang
    variable dockCur
    if {$w eq $ed} {
        if {!$quiet} {
            edRaise $w
            focus $w
        }
        return
    }
    tipHide
    gitPopHide
    if {$ed ne "" && [winfo exists $ed]} {
        multiClear
        acHide
    }
    set ed $w
    interp alias {} ::qc::_edw {} ::qc::raw$w
    set host [winfo parent $w]
    # na janela principal só a aba exibida fica no grid
    if {$host eq ".pw.ed" && $dockCur ne $w} {
        if {$dockCur ne "" && [winfo exists $dockCur]} {grid remove $dockCur}
        grid $w -in .pw.ed -row 1 -column 1 -sticky nsew
        set dockCur $w
    }
    variable gut $host.gut
    variable file $TB($w,file)
    set want [expr {$TB($w,lang) ne "" ? $TB($w,lang) : $lang}]
    if {$want ne "" && ($want ne $lang || ![info exists TB($w,hltags)])} {
        setLang $want
    } elseif {$lang ne ""} {
        updateTitle
        # destaque que ficou pela metade (etapas) ou edições sem destaque
        if {[info exists TB($w,dirty)]} {schedHighlight}
    }
    acSched $w
    unusedSched 100
    gitRefresh $w
    tabActiveHook
    $host.sy set {*}[$w yview]
    $host.sx set {*}[$w xview]
    if {[winfo ismapped [fb]]} {markAll}
    treeReveal
    updateCursor
    mdApply
    splitMark
    if {!$quiet} {
        edRaise $w
        focus $w
    }
}

# --- abas desacopladas -----------------------------------------------------
# A aba vai para uma janela própria (.flN, com o editor em .flN.ed.t e a
# pré-visualização do Markdown em .flN.md) e sai da
# barra de abas, mas continua em ::qc::tabs. A janela principal sempre fica
# com pelo menos uma aba.

# O editor old foi trocado por new: atualiza tudo o que guarda o caminho.
proc qc::retarget {old new} {
    variable TB
    variable tabs
    variable R
    variable navStack
    foreach k [array names TB $old,*] {
        set TB($new,[string range $k [string length $old,] end]) $TB($k)
        unset TB($k)
    }
    set i [lsearch -exact $tabs $old]
    if {$i >= 0} {lset tabs $i $new}
    if {[info exists R(ed)] && $R(ed) eq $old} {set R(ed) $new}
    set navStack [lmap n $navStack {
        if {[lindex $n 1] eq $old} {lset n 1 $new}
        set n
    }]
    set ::qc::moved($old) $new
}

# Caminho atual de um editor que pode ter mudado de janela.
proc qc::edResolve {w} {
    while {![winfo exists $w] && [info exists ::qc::moved($w)]} {
        set w $::qc::moved($w)
    }
    return $w
}

# Tira o editor old de cena (antes de destruí-lo).
proc qc::edDrop {old} {
    if {$old eq $::qc::ed} {
        tipHide
        multiClear
        acHide
        set ::qc::ed ""
    }
    if {$old eq $::qc::dockCur} {set ::qc::dockCur ""}
    unset -nocomplain ::qc::gutO($old)
}

# Monta a área de um editor (números, texto em h.t, barras, busca) no
# quadro h e passa para ela o editor w, que é destruído.
proc qc::hostBuild {h w} {
    variable C
    variable cfg
    ttk::frame $h
    canvas $h.gut -background $C(gutbg) -highlightthickness 0 -bd 0 \
        -width [$::qc::gut cget -width]
    ttk::scrollbar $h.sy -orient vertical -command [list qc::hostScroll $h yview]
    ttk::scrollbar $h.sx -orient horizontal -command [list qc::hostScroll $h xview]
    buildFindBar $h.find

    edCreate $h.t $w
    retarget $w $h.t
    edDrop $w
    destroy $w
    catch {interp alias {} $w {}}

    grid $h.gut -row 0 -column 0 -sticky nsew
    grid $h.t -row 0 -column 1 -sticky nsew
    grid $h.sy -row 0 -column 2 -sticky ns
    grid $h.sx -row 1 -column 1 -sticky ew
    grid $h.find -row 2 -column 0 -columnspan 3 -sticky ew
    grid columnconfigure $h 1 -weight 1
    grid rowconfigure $h 0 -weight 1
    grid remove $h.find
    if {$cfg(wrap)} {grid remove $h.sx}
    bindGutter $h.gut
    bind $h.gut <Configure> [list qc::edConfigure $h.t]
}

# Quadro que contém a área do editor w fora da barra de abas: a janela
# desacoplada (.flN) ou o painel da divisão (.pw.svN).
proc qc::hostFrame {w} {
    return [winfo parent [winfo parent $w]]
}

proc qc::isSplit {host} {
    string match .pw.sv* $host
}

# Editor embutido na prévia da busca em arquivos (.ff.pf.eN).
proc qc::isEmbed {host} {
    string match .ff.* $host
}

proc qc::undock {{w ""} {geom ""}} {
    variable C
    variable cfg
    variable dockCur
    if {$w eq ""} {set w $::qc::ed}
    if {![winfo exists $w] || [winfo parent $w] ne ".pw.ed"} {return}
    set docked [dockedTabs]
    set j [lsearch -exact $docked $w]
    set shown [expr {$w eq $dockCur}]

    set top .fl[incr ::qc::tabSeq]
    set h $top.ed
    toplevel $top -background $C(ui)
    wm withdraw $top
    if {$geom eq ""} {
        set gw [expr {max(500, [winfo width .pw.ed])}]
        # Markdown: espaço também para a pré-visualização
        if {$cfg(mdpreview) && $::qc::TB($w,lang) eq "markdown"} {
            set gw [expr {min($gw * 2, [winfo screenwidth .] * 9 / 10)}]
        }
        set gh [expr {max(350, [winfo height .pw.ed])}]
        set geom ${gw}x${gh}+[expr {[winfo rootx .pw.ed] + 40}]+[expr {[winfo rooty .pw.ed] + 40}]
    }
    wm geometry $top $geom
    wm minsize $top 300 200
    ttk::frame $top.head -style Head.TFrame
    ttk::label $top.head.l -style Head.TLabel -anchor w
    ttk::button $top.head.d -text "⇱ Acoplar" -style Head.TButton -takefocus 0 \
        -command [list qc::dock $h.t]
    pack $top.head.d -side right
    pack $top.head.l -side left -fill x -expand 1
    # editor | pré-visualização do Markdown (painel incluído só quando preciso)
    ttk::panedwindow $top.pw -orient horizontal
    hostBuild $h $w
    buildPreview $top.md $h
    $top.pw add $h -weight 1
    pack $top.head -side top -fill x
    pack $top.pw -side top -fill both -expand 1
    foreach {seq cmd} $::qc::globalKeys {catch {bind $top $seq $cmd}}
    wm protocol $top WM_DELETE_WINDOW [list qc::dock $h.t]

    # a janela principal mostra a aba vizinha (ou uma nova, se não sobrou)
    if {$shown} {
        set docked [dockedTabs]
        if {![llength $docked]} {lappend docked [newEditor]}
        activateTab [lindex $docked [expr {min($j, [llength $docked] - 1)}]]
    }
    # quando aparecer, a janela nova recebe o foco
    bind $h.t <Map> {
        bind %W <Map> {}
        catch {focus -force %W}
    }
    # foco do sistema na janela (sem widget lembrado): vai para o editor
    bind $top <FocusIn> [list apply {{top e} {
        if {[focus] eq $top && [winfo exists $e]} {focus $e}
    }} $top $h.t]
    wm deiconify $top
    # espera a janela aparecer: antes disso o foco não chega nela, e um
    # comando logo em seguida (Ctrl+S, Ctrl+F4) iria para a aba principal
    waitMapped $h.t
    activateTab $h.t
    floatTitle $h.t
    drawTabs
    set ::qc::status "Aba desacoplada (Ctrl+Shift+T ou fechar a janela acopla de volta)"
    return $top
}

proc qc::waitMapped {w {ms 1000}} {
    set t0 [clock milliseconds]
    while {[winfo exists $w] && ![winfo ismapped $w] && [clock milliseconds] - $t0 < $ms} {
        after 10 {set ::qc::mapWait 1}
        vwait ::qc::mapWait
    }
}

proc qc::dock {{w ""}} {
    if {$w eq ""} {set w $::qc::ed}
    if {![winfo exists $w] || [winfo parent $w] eq ".pw.ed"} {return}
    set emb [isEmbed [winfo parent $w]]
    # da prévia da busca sai só o editor; a janela continua
    set top [expr {$emb ? [winfo parent $w] : [hostFrame $w]}]
    set sp [isSplit [winfo parent $w]]
    set n .pw.ed.t[incr ::qc::tabSeq]
    edCreate $n $w
    retarget $w $n
    edDrop $w
    # ativa antes de destruir a janela: senão o Tk devolve o foco ao último
    # editor que o teve na janela principal
    activateTab $n
    if {$sp} {splitOff}
    destroy $top
    catch {interp alias {} $w {}}
    if {$emb} {ffPvMode msg}
    drawTabs
    set ::qc::status [expr {$sp ? "Divisão fechada" : $emb ? "Aberto na barra de abas" : "Aba acoplada"}]
}

# Ctrl+Shift+T
proc qc::toggleDock {} {
    if {[winfo parent $::qc::ed] eq ".pw.ed"} {undock} else {dock}
}

# --- divisão do editor -------------------------------------------------------
# Uma aba pode ficar num segundo painel da janela principal, à direita
# (horizontal) ou abaixo (vertical) da barra de abas. Como a aba desacoplada,
# ela sai da barra mas continua em ::qc::tabs; o painel (.pw.svN, editor em
# .pw.svN.ed.t) fica com .pw.ed num panedwindow (.pw.spl) que ocupa o lugar
# de .pw.ed em .pw só enquanto há divisão.

# Editor que está na divisão ("" se não há).
proc qc::splitEd {} {
    foreach w $::qc::tabs {
        if {[isSplit [winfo parent $w]]} {return $w}
    }
    return ""
}

# Leva a aba w (padrão: a ativa) para a divisão, à direita (horizontal) ou
# abaixo (vertical). Se já está lá, só muda a orientação; outra aba que
# estivesse lá volta para a barra.
proc qc::splitTab {orient {w ""}} {
    variable C
    variable dockCur
    if {$w eq ""} {set w $::qc::ed}
    if {![winfo exists $w]} {return}
    set host [winfo parent $w]
    if {[isSplit $host]} {
        splitLayout $orient [hostFrame $w]
        return
    }
    if {$host ne ".pw.ed"} {
        set ::qc::status "A aba está numa janela própria: acople-a antes de dividir"
        return
    }
    set old [splitEd]
    if {$old ne ""} {dock $old}
    set docked [dockedTabs]
    set j [lsearch -exact $docked $w]
    set shown [expr {$w eq $dockCur}]

    set sv .pw.sv[incr ::qc::tabSeq]
    ttk::frame $sv
    ttk::frame $sv.head -style Head.TFrame
    frame $sv.head.bar -height 2 -background $C(trough)
    ttk::label $sv.head.l -style Head.TLabel -anchor w
    ttk::button $sv.head.x -text ✕ -style Head.TButton -takefocus 0 \
        -command [list qc::dock $sv.ed.t]
    ttk::button $sv.head.o -style Head.TButton -takefocus 0
    pack $sv.head.bar -side top -fill x
    pack $sv.head.x $sv.head.o -side right
    pack $sv.head.l -side left -fill x -expand 1 -padx {6 0}
    hostBuild $sv.ed $w
    pack $sv.head -side top -fill x
    pack $sv.ed -side top -fill both -expand 1
    # a janela principal mostra a aba vizinha (antes de qualquer update: sem
    # ela, não há editor ativo)
    if {$shown} {
        set docked [dockedTabs]
        if {![llength $docked]} {lappend docked [newEditor]}
        activateTab [lindex $docked [expr {min($j, [llength $docked] - 1)}]]
    }
    splitLayout $orient $sv
    activateTab $sv.ed.t
    floatTitle $sv.ed.t
    drawTabs
    set ::qc::status "Editor dividido (✕ no painel ou Ctrl+Shift+T junta de volta)"
}

# Põe .pw.ed e o painel sv lado a lado (horizontal) ou um sobre o outro.
proc qc::splitLayout {orient sv} {
    if {$orient ni {horizontal vertical}} {set orient horizontal}
    if {[winfo exists .pw.spl] && [.pw.spl cget -orient] eq $orient} {return}
    set pos ""
    catch {set pos [.pw sashpos 0]}
    if {[winfo exists .pw.spl]} {
        .pw forget .pw.spl
        destroy .pw.spl
    } else {
        .pw forget .pw.ed
    }
    # o panedwindow é criado depois dos painéis: precisa ficar abaixo deles
    ttk::panedwindow .pw.spl -orient $orient
    lower .pw.spl
    .pw.spl add .pw.ed -weight 1
    .pw.spl add $sv -weight 1
    .pw insert 0 .pw.spl -weight 3
    $sv.head.o configure \
        -text [expr {$orient eq "horizontal" ? "⇅ Abaixo" : "⇆ Ao lado"}] \
        -command [list qc::splitTab [expr {$orient eq "horizontal" ? "vertical" : "horizontal"}] $sv.ed.t]
    update idletasks
    if {$pos ne ""} {catch {.pw sashpos 0 $pos}}
    set n [expr {$orient eq "horizontal" ? [winfo width .pw.spl] : [winfo height .pw.spl]}]
    if {$n > 1} {catch {.pw.spl sashpos 0 [expr {$n / 2}]}}
}

# Desfaz o panedwindow da divisão (o painel em si é destruído por quem chama).
proc qc::splitOff {} {
    if {![winfo exists .pw.spl]} {return}
    set pos ""
    catch {set pos [.pw sashpos 0]}
    .pw forget .pw.spl
    destroy .pw.spl
    .pw insert 0 .pw.ed -weight 3
    update idletasks
    if {$pos ne ""} {catch {.pw sashpos 0 $pos}}
}

# Faixa colorida no painel da divisão quando o editor dele é o ativo.
proc qc::splitMark {} {
    set e [splitEd]
    if {$e eq ""} {return}
    set act [expr {$e eq $::qc::ed}]
    [hostFrame $e].head.bar configure \
        -background [expr {$act ? $::qc::C(accent) : $::qc::C(trough)}]
}

# Título da janela de uma aba desacoplada.
proc qc::floatTitle {w} {
    if {[winfo parent $w] eq ".pw.ed"} {return}
    set top [hostFrame $w]
    if {![winfo exists $top.head]} {return}
    set f $::qc::TB($w,file)
    set name [expr {$f eq "" ? "Sem título" : [file tail $f]}]
    set mod [expr {[$w edit modified] ? " •" : ""}]
    set dir [expr {$f eq "" ? "" : "  —  [file dirname $f]"}]
    set host [winfo parent $w]
    if {![isSplit $host] && ![isEmbed $host]} {wm title $top "$name$mod$dir  —  qconsole"}
    $top.head.l configure -text "$name$mod"
}

# Aba para um arquivo novo: reaproveita a ativa se for "Sem título" e vazia.
proc qc::freshTab {} {
    variable ed
    if {
        $ed ne "" && $::qc::TB($ed,file) eq "" && ![$ed edit modified]
        && [$ed compare end-1c == 1.0]
    } {
        return $ed
    }
    set w [newEditor]
    activateTab $w
    return $w
}

# Aba de pré-visualização reaproveitável: na barra principal e sem alterações.
proc qc::previewTab {} {
    foreach w [dockedTabs] {
        if {[info exists ::qc::TB($w,preview)] && $::qc::TB($w,preview)
            && ![$w edit modified]} {
            return $w
        }
    }
    return ""
}

# A aba deixa de ser pré-visualização (fica aberta).
proc qc::pinTab {w} {
    if {[info exists ::qc::TB($w,preview)] && $::qc::TB($w,preview)} {
        set ::qc::TB($w,preview) 0
        drawTabs
    }
}

proc qc::tabForFile {path} {
    foreach w $::qc::tabs {
        if {$path ne "" && $::qc::TB($w,file) eq $path} {return $w}
    }
    return ""
}

# Fecha a aba (perguntando se há alterações). A última aba não some: vira
# "Sem título".
proc qc::closeTab {w} {
    variable tabs
    variable TB
    if {![winfo exists $w]} {return 1}
    if {[$w edit modified]} {
        activateTab $w
        if {![confirmDiscard]} {return 0}
    }
    set host [winfo parent $w]
    set docked [dockedTabs]
    if {$host eq ".pw.ed" && [llength $docked] == 1} {
        activateTab $w
        set TB($w,preview) 0
        variable file ""
        setContent ""
        set ::qc::status "Arquivo fechado"
        return 1
    }
    set i [lsearch -exact $tabs $w]
    set tabs [lreplace $tabs $i $i]
    if {$host eq ".pw.ed"} {
        if {$w eq $::qc::dockCur} {
            set j [lsearch -exact $docked $w]
            set docked [lreplace $docked $j $j]
            activateTab [lindex $docked [expr {min($j, [llength $docked] - 1)}]]
        }
        edDrop $w
        destroy $w
    } else {
        if {$w eq $::qc::ed} {activateTab $::qc::dockCur}
        edDrop $w
        set emb [isEmbed $host]
        set top [expr {$emb ? $host : [hostFrame $w]}]
        if {[isSplit [winfo parent $w]]} {splitOff}
        destroy $top
        if {$emb} {ffPvMode msg}
    }
    catch {interp alias {} $w {}}
    array unset TB $w,*
    drawTabs
    return 1
}

proc qc::closeOtherTabs {w} {
    foreach t $::qc::tabs {
        if {$t ne $w && ![closeTab $t]} {break}
    }
    if {[winfo exists $w]} {activateTab $w}
}

# Ctrl+Tab / Ctrl+Shift+Tab (e Ctrl+PgDn / Ctrl+PgUp)
proc qc::cycleTab {d} {
    set tabs [dockedTabs]
    set n [llength $tabs]
    if {$n < 2} {
        if {$n && $::qc::ed ne $::qc::dockCur} {activateTab $::qc::dockCur}
        return
    }
    set i [lsearch -exact $tabs $::qc::dockCur]
    activateTab [lindex $tabs [expr {($i + $d) % $n}]]
}

# Link da saída: volta para a aba onde o programa foi executado.
proc qc::gotoTabLine {w line col} {
    set w [edResolve $w]
    if {[winfo exists $w]} {activateTab $w}
    gotoLine $line $col
}

proc qc::buildTabBar {c} {
    variable C
    # nome da aba de pré-visualização (em itálico)
    catch {font create QcTabPv {*}[font actual TkDefaultFont] -slant italic}
    set h [expr {[font metrics TkDefaultFont -linespace] + 12}]
    canvas $c -height $h -background $C(trough) -highlightthickness 0 -bd 0 \
        -xscrollincrement 24
    # só redesenha se a largura mudou: drawTabs recria os itens, o que gera
    # <Enter> na aba sob o mouse e pode realimentar <Configure>
    bind $c <Configure> {
        if {%w != [set ::qc::tabBarW]} { set ::qc::tabBarW %w; qc::drawTabs }
    }
    bind $c <MouseWheel> {%W xview scroll [expr {%D > 0 ? -1 : 1}] units}
    catch {bind $c <Button-4> {%W xview scroll -1 units}}
    catch {bind $c <Button-5> {%W xview scroll 1 units}}
    catch {bind $c <Shift-Button-4> {%W xview scroll -1 units}}
    catch {bind $c <Shift-Button-5> {%W xview scroll 1 units}}
    # abas que não cabem: ‹ N e N › (quantas estão escondidas de cada lado) e
    # ▾ (lista de todas), por cima do canto direito da barra
    set v [frame $c.nav -background $C(ui)]
    foreach {b t cmd} {
        l ‹ {qc::tabNavGo -1} r › {qc::tabNavGo 1} m ▾ {qc::tabNavMenu}
    } {
        label $v.$b -text $t -background $C(ui) -foreground $C(uifg) \
            -font TkDefaultFont -padx 6 -pady 0 -bd 0
        pack $v.$b -side left -fill y
        bind $v.$b <1> $cmd
        bind $v.$b <Enter> {%W configure -background $::qc::C(uiactive)}
        bind $v.$b <Leave> {%W configure -background $::qc::C(ui)}
        bind $v.$b <MouseWheel> [string map [list %W $c] [bind $c <MouseWheel>]]
        catch {bind $v.$b <Button-4> [list $c xview scroll -1 units]}
        catch {bind $v.$b <Button-5> [list $c xview scroll 1 units]}
    }
    $c configure -xscrollcommand qc::tabNavUpdate
    menu .tabnavm -tearoff 0
    # duplo clique no espaço vazio: novo arquivo
    bind $c <Double-1> {if {[%W find withtag current] eq ""} qc::newFile}
    # arrastar uma aba para os lados muda a ordem (o clique na aba marca o início)
    bind $c <B1-Motion> {qc::tabDrag %W %x}
    bind $c <ButtonRelease-1> {qc::tabDrop %W}

    set m [menu .tabpop -tearoff 0]
    $m add command -label "Fechar" -accelerator Ctrl+F4 \
        -command {qc::closeTab $::qc::tabMenuW}
    $m add command -label "Fechar as outras" \
        -command {qc::closeOtherTabs $::qc::tabMenuW}
    $m add command -label "Fechar as da esquerda" \
        -command {qc::closeSideTabs $::qc::tabMenuW 0}
    $m add command -label "Fechar as da direita" \
        -command {qc::closeSideTabs $::qc::tabMenuW 1}
    $m add command -label "Desacoplar em nova janela" -accelerator Ctrl+Shift+T \
        -command {qc::undock $::qc::tabMenuW}
    $m add command -label "Abrir à direita" -accelerator Ctrl+\\ \
        -command {qc::splitTab horizontal $::qc::tabMenuW}
    $m add command -label "Abrir abaixo" -accelerator Ctrl+| \
        -command {qc::splitTab vertical $::qc::tabMenuW}
    $m add separator
    $m add command -label "Copiar caminho" -command {
        set f $::qc::TB($::qc::tabMenuW,file)
        if {$f ne ""} { clipboard clear; clipboard append $f }
    }
}

proc qc::tabMenu {w X Y} {
    set ::qc::tabMenuW $w
    set d [dockedTabs]
    set i [lsearch -exact $d $w]
    .tabpop entryconfigure "Fechar as da esquerda" -state [expr {$i > 0 ? "normal" : "disabled"}]
    .tabpop entryconfigure "Fechar as da direita" \
        -state [expr {$i >= 0 && $i < [llength $d] - 1 ? "normal" : "disabled"}]
    .tabpop entryconfigure "Copiar caminho" \
        -state [expr {$::qc::TB($w,file) eq "" ? "disabled" : "normal"}]
    tk_popup .tabpop $X $Y
}

set ::qc::tabBarW 0

# Fecha as abas da barra à direita (right=1) ou à esquerda de w; para se o
# usuário cancelar o fechamento de alguma (arquivo modificado).
proc qc::closeSideTabs {w right} {
    set d [dockedTabs]
    set i [lsearch -exact $d $w]
    if {$i < 0} {return}
    set side [expr {$right ? [lrange $d $i+1 end] : [lreverse [lrange $d 0 $i-1]]}]
    foreach t $side {
        if {[winfo exists $t] && ![closeTab $t]} {break}
    }
    if {[winfo exists $w]} {activateTab $w}
}

# --- arrastar abas ---
# TBX: {aba x0 x1} de cada aba desenhada; DRAG: aba pressionada e x inicial.

proc qc::tabPress {w x} {
    variable DRAG
    set DRAG [list $w $x 0]
    activateTab $w
}

proc qc::tabDrag {c x} {
    variable DRAG
    variable TBX
    if {![info exists DRAG] || ![llength $DRAG]} {return}
    lassign $DRAG w x0 on
    if {![winfo exists $w]} {set DRAG {}; return}
    if {!$on} {
        if {abs($x - $x0) < 8} {return}
        set DRAG [list $w $x0 1]
        $c configure -cursor sb_h_double_arrow
    }
    set cx [$c canvasx $x]
    set me [lsearch -exact -index 0 $TBX $w]
    if {$me < 0} {return}
    lassign [lindex $TBX $me] - mx0 mx1
    set ww [expr {$mx1 - $mx0}]
    foreach r $TBX {
        lassign $r t tx0 tx1
        if {$t eq $w || $cx < $tx0 || $cx > $tx1} {continue}
        set wt [expr {$tx1 - $tx0}]
        # só troca quando o ponteiro ficaria sobre a aba depois da troca
        # (abas de larguras diferentes não ficam trocando de lugar)
        if {$tx0 > $mx0} {
            if {$cx < $mx0 + $wt} {return}
            tabMove $w $t 1
        } else {
            if {$cx > $tx0 + $ww} {return}
            tabMove $w $t 0
        }
        return
    }
}

proc qc::tabDrop {c} {
    variable DRAG
    if {[info exists DRAG] && [llength $DRAG] && [lindex $DRAG 2]} {
        $c configure -cursor ""
    }
    set DRAG {}
}

# Põe a aba w logo depois (after=1) ou antes da aba t.
proc qc::tabMove {w t after} {
    variable tabs
    set l [lsearch -exact -all -inline -not $tabs $w]
    set i [lsearch -exact $l $t]
    if {$i < 0} {return}
    if {$after} {incr i}
    set tabs [linsert $l $i $w]
    drawTabs
}

# Só altera a barra de status se o texto mudou (evita relayout à toa).
proc qc::setStatus {msg} {
    if {$::qc::status ne $msg} {set ::qc::status $msg}
}

proc qc::drawTabs {} {
    variable tabs
    variable TB
    variable C
    set c .pw.ed.tabs
    if {![winfo exists $c]} {return}
    $c delete all
    set h [winfo reqheight $c]
    # nomes repetidos ganham o nome da pasta
    set tails {}
    foreach w $tabs {
        if {$TB($w,file) ne ""} {dict incr tails [file tail $TB($w,file)]}
    }
    set x 0
    set ax0 0
    set ax1 0
    set n 0
    set ::qc::TBX {}
    set ::qc::TBN {}
    foreach w [dockedTabs] {
        incr n
        set f $TB($w,file)
        set name [expr {$f eq "" ? "Sem título" : [file tail $f]}]
        if {$f ne "" && [dict get $tails [file tail $f]] > 1} {
            append name " — [file tail [file dirname $f]]"
        }
        dict set ::qc::TBN $w $name
        set act [expr {$w eq $::qc::dockCur}]
        set bg [expr {$act ? $C(edbg) : $C(trough)}]
        set fg [expr {$act ? "#e0e0e0" : "#8a8a8a"}]
        set mod [$w edit modified]
        set cy [expr {$h / 2 + 1}]
        set pv [expr {[info exists TB($w,preview)] && $TB($w,preview)}]
        set tt [$c create text [expr {$x + 12}] $cy -anchor w -text $name \
            -fill $fg -font [expr {$pv ? "QcTabPv" : "TkDefaultFont"}] -tags [list tab$n]]
        set tx [lindex [$c bbox $tt] 2]
        # O botão de fechar recebe os eventos por uma área fixa; o glifo fica
        # "disabled" (fora da detecção do mouse). ● é mais largo que ×: se o
        # glifo fosse o alvo, com o mouse na borda <Enter> trocaria ● por ×,
        # o mouse ficaria fora, <Leave> voltaria ● e o ciclo não terminaria.
        $c create rectangle [expr {$tx + 5}] 4 [expr {$tx + 23}] [expr {$h - 4}] \
            -fill $bg -outline "" -tags [list cls$n]
        set xx [$c create text [expr {$tx + 14}] $cy -anchor center \
            -text [expr {$mod ? "●" : "×"}] -fill $fg -font TkDefaultFont \
            -state disabled]
        set x1 [expr {$tx + 26}]
        $c create rectangle $x 0 $x1 $h -fill $bg -outline "" -tags [list tab$n]
        $c create line $x1 4 $x1 [expr {$h - 4}] -fill $C(ui)
        if {$act} {
            $c create rectangle $x 0 $x1 2 -fill $C(accent) -outline "" -tags [list tab$n]
            set ax0 $x
            set ax1 $x1
        }
        $c lower tab$n
        $c raise $tt
        lappend ::qc::TBX [list $w $x $x1]
        $c bind tab$n <1> [list qc::tabPress $w %x]
        $c bind tab$n <Double-1> [list qc::pinTab $w]
        $c bind tab$n <2> [list qc::closeTab $w]
        $c bind tab$n <3> [list qc::tabMenu $w %X %Y]
        $c bind tab$n <Enter> [list qc::setStatus $f]
        $c bind cls$n <1> [list qc::closeTab $w]
        $c bind cls$n <2> [list qc::closeTab $w]
        $c bind cls$n <Enter> [list $c itemconfigure $xx -text × -fill #ffffff]
        $c bind cls$n <Leave> [list $c itemconfigure $xx \
            -text [expr {$mod ? "●" : "×"}] -fill $fg]
        set x [expr {$x1 + 1}]
    }
    # mantém a aba ativa à vista
    set W [winfo width $c]
    if {$x <= $W} {
        place forget $c.nav
        $c configure -scrollregion [list 0 0 $W $h]
        $c xview moveto 0
        return
    }
    tabNavUpdate
    place $c.nav -relx 1 -y 0 -anchor ne -relheight 1
    # a última aba também precisa sair de baixo dos botões
    set nav [winfo reqwidth $c.nav]
    $c configure -scrollregion [list 0 0 [expr {$x + $nav}] $h]
    tabScrollShow $ax0 $ax1
    tabNavUpdate
}

# Rola a barra o mínimo para mostrar o trecho x0..x1.
proc qc::tabScrollShow {x0 x1} {
    set c .pw.ed.tabs
    set W [expr {[winfo width $c] - [winfo reqwidth $c.nav]}]
    set total [lindex [$c cget -scrollregion] 2]
    set inc [$c cget -xscrollincrement]
    set left [$c canvasx 0]
    if {$x0 < $left || $x1 - $x0 > $W} {
        set to [expr {floor(double($x0) / $inc) * $inc}]
    } elseif {$x1 > $left + $W} {
        set to [expr {ceil(double($x1 - $W) / $inc) * $inc}]
    } else {
        return
    }
    $c xview moveto [expr {$to / $total}]
    tabNavUpdate
}

# Abas escondidas (no todo ou em parte) à esquerda e à direita: {esq dir},
# cada uma uma lista de itens de TBX.
proc qc::tabHidden {} {
    set c .pw.ed.tabs
    set a [$c canvasx 0]
    set b [expr {$a + [winfo width $c] - [winfo reqwidth $c.nav]}]
    set l {}
    set r {}
    foreach t $::qc::TBX {
        lassign $t - x0 x1
        if {$x0 < $a} {lappend l $t} elseif {$x1 > $b} {lappend r $t}
    }
    return [list $l $r]
}

# Quantidades nos botões ‹ › (chamado também a cada rolagem da barra).
proc qc::tabNavUpdate {args} {
    variable C
    set v .pw.ed.tabs.nav
    if {![winfo exists $v] || ![info exists ::qc::TBX]} {return}
    # largura fixa: os botões não mudam de lugar ao rolar
    set wd [expr {[string length [llength $::qc::TBX]] + 2}]
    lassign [tabHidden] l r
    foreach {b n t} [list l [llength $l] "‹ [llength $l]" r [llength $r] "[llength $r] ›"] {
        if {!$n} {set t [expr {$b eq "l" ? "‹" : "›"}]}
        $v.$b configure -text $t -width $wd -foreground [expr {$n ? $C(uifg) : "#5a5a5a"}]
    }
}

# Mostra a próxima aba escondida à esquerda (-1) ou à direita (1).
proc qc::tabNavGo {dir} {
    lassign [tabHidden] l r
    set t [expr {$dir < 0 ? [lindex $l end] : [lindex $r 0]}]
    if {$t ne ""} {tabScrollShow {*}[lrange $t 1 2]}
}

# Lista de todas as abas, com a atual marcada.
proc qc::tabNavMenu {} {
    set m .tabnavm
    $m delete 0 end
    set ::qc::tabNavCur $::qc::dockCur
    foreach t $::qc::TBX {
        set w [lindex $t 0]
        $m add radiobutton -label "[dict get $::qc::TBN $w][expr {[$w edit modified] ? " ●" : ""}]" \
            -variable ::qc::tabNavCur -value $w -command [list qc::activateTab $w]
    }
    set b .pw.ed.tabs.nav
    tk_popup $m [winfo rootx $b] [expr {[winfo rooty $b] + [winfo height $b]}]
}

# ---------------------------------------------------------------------------
# Arquivos
# ---------------------------------------------------------------------------

proc qc::updateTitle {} {
    variable file
    set ::qc::TB($::qc::ed,file) $file
    drawTabs
    if {[winfo parent $::qc::ed] ne ".pw.ed"} {
        floatTitle $::qc::ed
        if {![isSplit [winfo parent $::qc::ed]]} {return}
    }
    set name [expr {$file eq "" ? "Sem título" : [file tail $file]}]
    set mod [expr {[$::qc::ed edit modified] ? " •" : ""}]
    set dir [expr {$file eq "" ? "" : "  —  [file dirname $file]"}]
    wm title . "$name$mod$dir  —  qconsole · [lget name]"
}

proc qc::confirmDiscard {} {
    if {![$::qc::ed edit modified]} {return 1}
    set f $::qc::TB($::qc::ed,file)
    set name [expr {$f eq "" ? "Sem título" : [file tail $f]}]
    set r [tk_messageBox -parent [winfo toplevel $::qc::ed] -icon warning -type yesnocancel \
        -title qconsole -message "Salvar as alterações em \"$name\"?" \
        -detail [expr {$f eq "" ? "O texto ainda não foi salvo em um arquivo."
            : "O arquivo foi modificado.\n[file nativename $f]"}]]
    switch -- $r {
        yes {return [save]}
        no {return 1}
        default {return 0}
    }
}

proc qc::setContent {data} {
    variable ed
    multiClear
    foreach t [foldTags] {::qc::_edw tag delete $t}
    $ed delete 1.0 end
    $ed insert 1.0 $data
    $ed edit reset
    $ed edit modified 0
    $ed mark set insert 1.0
    $ed see 1.0
    ::qc::_edw tag remove errline 1.0 end
    ::qc::_edw tag remove warnline 1.0 end
    qc::clearLineMsgs
    highlight
    updateTitle
}

proc qc::newFile {} {
    freshTab
    variable file ""
    setContent ""
    set ::qc::status "Novo arquivo ([lget name])"
}

proc qc::newFromTemplate {label} {
    freshTab
    set ver [langVersion]
    variable file ""
    set text [dict get [lget templates] $label]
    if {$ver ne ""} {
        set text [string map [list @VERSION@ $ver] $text]
    } else {
        # versão desconhecida: tira as linhas que dependem dela
        set text [join [lsearch -all -inline -not [split $text \n] *@VERSION@*] \n]
    }
    setContent $text
    set ::qc::status "Modelo $label · Ctrl+R executa"
}

proc qc::closeFile {} {
    closeTab $::qc::ed
}

proc qc::fileTypes {} {
    variable langs
    variable lang
    set out [list [list [lget name] [lget ext]]]
    set seen [list [lget ext]]
    foreach id $langs {
        set ext [lget ext $id]
        if {[llength $ext] && $ext ni $seen} {
            lappend seen $ext
            set name [lget name $id]
            # "Scheme (Kawa)" -> "Scheme" quando outras usam as mesmas extensões
            regsub { \(.*\)$} $name {} name
            lappend out [list $name $ext]
        }
    }
    lappend out {"Todos os arquivos" *}
    return $out
}

# Linguagem de um arquivo pela extensão. Quando várias usam a mesma (as
# implementações de Scheme), decide o hook detect com o conteúdo (data, ou
# lido do arquivo); sem indicação, fica a linguagem atual (keep) ou a
# primeira com interpretador instalado.
proc qc::langForFile {path {data ""} {keep 0}} {
    variable langs
    set ext [string tolower [file extension $path]]
    set cands {}
    foreach id $langs {
        if {$ext in [lget ext $id]} {lappend cands $id}
    }
    if {[llength $cands] < 2} {return [lindex $cands 0]}
    if {$data eq "" && [file isfile $path]} {catch {set data [readFile $path]}}
    foreach id $cands {
        set h [hook detect $id]
        if {$h eq ""} {continue}
        if {![catch {$h $data $path} r] && $r in $cands} {return $r}
        break
    }
    if {$keep && $::qc::lang in $cands} {return $::qc::lang}
    return [firstInstalled $cands]
}

# Primeira das linguagens ids com interpretador encontrado (ou a primeira).
proc qc::firstInstalled {ids} {
    foreach id $ids {
        set rn [currentRunner $id]
        if {$rn ne "" && [findExe $rn $id] ne ""} {return $id}
    }
    return [lindex $ids 0]
}

# Nomes que não estão na lista de linguagens: "scheme" (de configurações
# antigas, -lang scheme, cercas ```scheme) vira a implementação padrão.
proc qc::langAlias {id} {
    if {$id eq "scheme" && $id ni $::qc::langs} {
        set ids [lsearch -all -inline -glob $::qc::langs scheme-*]
        if {[llength $ids]} {return [firstInstalled $ids]}
    }
    return $id
}

# preview=1 (clique no painel de arquivos): abre numa aba de pré-visualização,
# como no Sublime. Ela é reaproveitada pelo próximo arquivo aberto assim, a
# menos que tenha sido modificada ou fixada (duplo clique na aba ou na árvore).
proc qc::openFile {{path ""} {preview 0}} {
    variable cfg
    if {$path eq ""} {
        set dir [expr {$cfg(lastdir) ne "" && [file isdirectory $cfg(lastdir)] ? $cfg(lastdir) : [pwd]}]
        set path [chooseFile "Abrir" $dir]
        if {$path eq ""} {return}
    }
    # já aberto: só muda para a aba dele
    set w [tabForFile [file normalize $path]]
    if {$w ne ""} {
        if {!$preview} {pinTab $w}
        activateTab $w
        return
    }
    if {[catch {readFile $path} data]} {
        tk_messageBox -parent . -icon error -title qconsole \
            -message "Não foi possível abrir o arquivo." -detail $data
        return
    }
    if {[string index $data end] eq "\n"} {set data [string range $data 0 end-1]}
    set pv [expr {$preview ? [previewTab] : ""}]
    if {$pv ne ""} {activateTab $pv} else {freshTab}
    set ::qc::TB($::qc::ed,preview) $preview
    variable file [file normalize $path]
    set cfg(lastdir) [file dirname $file]
    set id [langForFile $file $data]
    if {$id ne "" && $id ne $::qc::lang} {setLang $id}
    setContent $data
    set ::qc::TB($::qc::ed,sig) [fileSig $file]
    gitRefresh $::qc::ed
    addRecent $file
    treeReveal
    set ::qc::status "Aberto: $file"
    tabActiveHook
}

# hook tabActive: a aba ficou ativa ou recebeu um arquivo (ex.: preparar o
# índice do projeto em segundo plano).
proc qc::tabActiveHook {} {
    set h [hook tabActive]
    if {$h ne ""} {catch {$h}}
}

proc qc::save {} {
    variable file
    if {$file eq ""} {return [saveAs]}
    return [fmtAfterSave [saveTo $file]]
}

proc qc::saveAs {} {
    variable cfg
    variable file
    set h [hook defaultExt]
    set ext [expr {$h ne "" ? [$h [$::qc::ed get 1.0 end-1c]] : [lindex [lget ext] 0]}]
    set opts [list -parent . -title "Salvar como" -filetypes [fileTypes]]
    if {$ext ne ""} {lappend opts -defaultextension $ext}
    if {$file ne ""} {
        lappend opts -initialdir [file dirname $file] -initialfile [file tail $file]
    } elseif {$cfg(lastdir) ne "" && [file isdirectory $cfg(lastdir)]} {
        lappend opts -initialdir $cfg(lastdir)
    }
    set path [tk_getSaveFile {*}$opts]
    if {$path eq ""} {return 0}
    return [fmtAfterSave [saveTo [file normalize $path]]]
}

# Salva todas as abas modificadas. Com ask, as sem arquivo pedem um nome
# (Salvar como); sem ask, são deixadas como estão. Devolve 0 se algum
# salvamento falhou ou foi cancelado.
proc qc::saveAll {{ask 1}} {
    variable ed
    set cur $ed
    set ok 1
    set n 0
    foreach w $::qc::tabs {
        if {![winfo exists $w] || ![$w edit modified]} {continue}
        set f $::qc::TB($w,file)
        if {$f ne ""} {
            if {[saveTo $f $w]} {incr n} else {set ok 0}
        } elseif {$ask} {
            activateTab $w
            if {[saveAs]} {incr n} else {set ok 0}
        }
    }
    if {$ed ne $cur && [winfo exists $cur]} {activateTab $cur}
    set ::qc::status [expr {$n ? "$n arquivo(s) salvo(s)" : "Nada a salvar"}]
    return $ok
}

# Salva o editor w (padrão: a aba ativa) em path.
proc qc::saveTo {path {w ""}} {
    variable ed
    variable cfg
    variable TB
    if {$w eq ""} {set w $ed}
    if {![diskSaveOk $w $path]} {return 0}
    set fmtErr [formatOnSave $w]
    set data [$w get 1.0 end-1c]
    if {$data ne "" && [string index $data end] ne "\n"} {append data \n}
    if {[catch {writeFile $path $data} err]} {
        tk_messageBox -parent . -icon error -title qconsole \
            -message "Não foi possível salvar o arquivo." -detail $err
        return 0
    }
    set TB($w,file) $path
    set TB($w,preview) 0
    set TB($w,sig) [fileSig $path]
    gitRefresh $w
    set cfg(lastdir) [file dirname $path]
    $w edit modified 0
    addRecent $path
    if {$w eq $ed} {
        variable file $path
        updateTitle
    } else {
        drawTabs
    }
    if {$cfg(folder) ne "" && [string first [file normalize $cfg(folder)]/ $path] == 0} {
        refreshFolder
    }
    set ::qc::status "Salvo: $path"
    if {$fmtErr ne ""} {append ::qc::status "  (não formatado: $fmtErr)"}
    return 1
}

# --- Formatar ao salvar (cfg(fmtsave.<lang>)) -------------------------------
# Formatador interno (hook reformat): roda antes de gravar, em saveTo.
# Ferramenta externa (tclfmt, scalafmt, ocamlformat…): roda em segundo plano
# depois de um Ctrl+S/Salvar como e, se mudar algo, salva de novo.

# O item do menu Editar segue a linguagem atual.
proc qc::updateFmtSaveMenu {} {
    set m .mb.edit
    set i [$m index "Formatar ao salvar"]
    set ok [expr {[llength [lget formatters]] || [hook reformat] ne ""}]
    $m entryconfigure $i -variable ::qc::cfg(fmtsave.$::qc::lang) \
        -state [expr {$ok ? "normal" : "disabled"}]
    set i [$m index "Verificar ao salvar"]
    if {![info exists ::qc::cfg(lintsave.$::qc::lang)]} {set ::qc::cfg(lintsave.$::qc::lang) 1}
    $m entryconfigure $i -variable ::qc::cfg(lintsave.$::qc::lang) \
        -state [expr {[llength [lget linters]] || [hook lint] ne "" ? "normal" : "disabled"}]
}

# Reformata o editor w com o formatador interno da linguagem dele, se a
# opção estiver ligada. Devolve a mensagem de erro do formatador, ou "" (o
# arquivo é salvo de qualquer jeito).
proc qc::formatOnSave {w} {
    set id [expr {[info exists ::qc::TB($w,lang)] ? $::qc::TB($w,lang) : $::qc::lang}]
    if {[lcfg fmtsave $id] ne "1"} {return ""}
    if {$w eq $::qc::ed && [extTool formatters] ne ""} {return ""}
    set h [hook reformat $id]
    if {$h eq ""} {return ""}
    set old [$w get 1.0 end-1c]
    if {[catch {$h $old} new]} {return $new}
    if {$w eq $::qc::ed} {
        applyFormatted $w $old $new
    } elseif {[string trimright $new \n] ne [string trimright $old \n]} {
        $w replace 1.0 end-1c $new
    }
    return ""
}

# Depois de salvar a aba ativa (ok = resultado de saveTo): dispara a
# ferramenta externa de formatação, se a opção estiver ligada.
proc qc::fmtAfterSave {ok} {
    if {!$ok} {return $ok}
    if {[lcfg fmtsave] eq "1" && [extTool formatters] ne ""} {
        formatCode 1
    }
    # com formatação em andamento, a verificação roda no fim dela (formatDone)
    if {![info exists ::qc::FT(save)] || !$::qc::FT(save)} {lintAfterSave}
    return $ok
}

# Verificar ao salvar (cfg(lintsave.<lang>), ligado por padrão).
proc qc::lintAfterSave {} {
    if {[lcfg lintsave] eq "1" && ([currentTool linters] ne "" || [hook lint] ne "")} {lint 1}
}

# --- arquivos alterados fora do editor ---------------------------------------
# Cada aba guarda em TB($w,sig) a data e o tamanho do arquivo quando foi
# aberto/salvo. A cada segundo (só com o qconsole em foco e sem diálogo
# aberto) as abas são conferidas; se o arquivo mudou, pergunta se recarrega.

proc qc::fileSig {path} {
    if {$path eq "" || [catch {file stat $path st}]} {return ""}
    return [list $st(mtime) $st(size)]
}

# Texto do arquivo como fica no editor (sem a quebra de linha final).
proc qc::diskText {path} {
    set data [readFile $path]
    if {[string index $data end] eq "\n"} {set data [string range $data 0 end-1]}
    return $data
}

proc qc::watchFiles {} {
    variable TB
    variable watchBusy
    after 1000 qc::watchFiles
    if {$watchBusy || [focus] eq "" || [grab current] ne ""} {return}
    set watchBusy 1
    try {
        foreach w $::qc::tabs {
            if {[winfo exists $w]} {watchCheck $w}
        }
        # commit, checkout… feitos fora do editor (ex.: no terminal)
        if {$::qc::ed ne "" && [winfo exists $::qc::ed]} {
            gitRefresh $::qc::ed
        }
    } finally {
        set watchBusy 0
    }
}

proc qc::watchCheck {w} {
    variable TB
    set f $TB($w,file)
    if {$f eq ""} {return}
    set old [expr {[info exists TB($w,sig)] ? $TB($w,sig) : ""}]
    set sig [fileSig $f]
    # "gone": o arquivo sumiu (removido ou renomeado por outro programa)
    if {$sig eq ""} {set sig gone}
    if {$sig eq $old} {return}
    set TB($w,sig) $sig
    if {$old eq ""} {return}
    if {$sig eq "gone"} {
        set ::qc::status "Arquivo removido do disco: $f"
        $w edit modified 1
        onModified $w
        return
    }
    # mudou só a data (touch, ou salvo igual por outro programa)
    if {[catch {diskText $f} data] || $data eq [$w get 1.0 end-1c]} {return}
    activateTab $w
    set mod [$w edit modified]
    set detail [expr {$mod
        ? "Esta aba tem alterações não salvas, que serão perdidas se recarregar."
        : "Esta aba não tem alterações não salvas."}]
    set r [tk_messageBox -parent [winfo toplevel $w] -icon question -type yesno \
        -default [expr {$mod ? "no" : "yes"}] -title qconsole \
        -message "\"[file tail $f]\" foi alterado fora do editor. Recarregar?" \
        -detail "$f\n\n$detail"]
    if {$r eq "yes" && [winfo exists $w]} {
        reloadTab $w $data
    } elseif {[winfo exists $w]} {
        # mantém a versão do editor: ela passa a ser diferente do disco
        $w edit modified 1
        onModified $w
    }
}

# Troca o conteúdo da aba pelo do disco, mantendo cursor e rolagem.
proc qc::reloadTab {w data} {
    activateTab $w
    set ins [$w index insert]
    set top [$w index @0,0]
    setContent $data
    $w mark set insert $ins
    $w yview $top
    updateCursor
    set ::qc::status "Recarregado: $::qc::TB($w,file)"
}

# Antes de gravar por cima: se o arquivo mudou no disco desde que foi
# aberto/salvo, confirma.
proc qc::diskSaveOk {w path} {
    variable TB
    if {$path ne $TB($w,file) || ![info exists TB($w,sig)]} {return 1}
    set sig [fileSig $path]
    if {$sig eq "" || $sig eq $TB($w,sig)} {return 1}
    if {![catch {diskText $path} data] && $data eq [$w get 1.0 end-1c]} {return 1}
    set r [tk_messageBox -parent [winfo toplevel $w] -icon warning -type yesno \
        -default no -title qconsole \
        -message "\"[file tail $path]\" foi alterado fora do editor. Sobrescrever?" \
        -detail "$path\n\nSalvar agora substitui a versão do disco pela do editor."]
    return [expr {$r eq "yes"}]
}

# --- alterações em relação ao git (HEAD) -----------------------------------
# Barra no gutter (verde: linhas novas, azul: alteradas, triângulo: linhas
# removidas) comparando o texto do editor, com o que ainda não foi salvo,
# com a versão do arquivo no HEAD. Passar o mouse na barra mostra o código
# antigo, com Reverter e Copiar.
#   TB(<ed>,gitdir)   {arquivo gitDir} ("" fora de um repositório)
#   TB(<ed>,gitsig)   assinatura do HEAD quando a versão foi lida
#   TB(<ed>,githeadf) arquivo temporário com a versão do HEAD ("" se não há)
#   TB(<ed>,githunks) {linhaAntiga nAntigas linhaNova nNovas linhasAntigas}
#   TB(<ed>,gitl)     dict linha -> índice do trecho (novas/alteradas)
#   TB(<ed>,gitd)     dict linha -> índice do trecho removido logo abaixo dela
# O diff é do próprio git (diff --no-index entre dois temporários), rodado
# em segundo plano um pouco depois da última edição.

namespace eval qc {
    variable gitExe [auto_execok git]
    variable gitPop ;# gitPop(ed|hunk|after|show)
    array set gitPop {ed "" hunk "" after "" show ""}
}

proc qc::gitOn {} {
    expr {$::qc::cfg(gitmarks) && $::qc::gitExe ne ""}
}

proc qc::gitToggle {} {
    variable TB
    foreach w $::qc::tabs {
        unset -nocomplain TB($w,gitsig)
        if {[gitOn]} {gitRefresh $w} else {gitClear $w}
    }
}

proc qc::gitTmp {w kind} {
    return [file join [tmpDir] git[regsub -all {\W} $w _].$kind]
}

proc qc::gitClear {w} {
    variable TB
    set had [expr {[info exists TB($w,gitl)] && ([dict size $TB($w,gitl)] || [dict size $TB($w,gitd)])}]
    set TB($w,githunks) {}
    set TB($w,gitl) {}
    set TB($w,gitd) {}
    set TB($w,githeadf) ""
    if {$had} {gitRedraw $w}
}

proc qc::gitRedraw {w} {
    if {$w eq $::qc::ed} {schedGutter} elseif {[winfo exists $w]} {otherGutter $w}
}

proc qc::gitHeadSig {gd} {
    set s {}
    foreach f [list HEAD logs/HEAD packed-refs] {
        lappend s [expr {[catch {file stat [file join $gd $f] st}] ? "" : "$st(mtime) $st(size)"}]
    }
    return $s
}

# Relê a versão do HEAD se o arquivo ou o HEAD mudaram; nesse caso refaz o
# diff.
proc qc::gitRefresh {w} {
    variable TB
    if {![winfo exists $w] || ![info exists TB($w,file)]} {return}
    if {![gitOn]} {return}
    set f $TB($w,file)
    if {$f eq "" || ![file exists $f]} {
        unset -nocomplain TB($w,gitsig)
        gitClear $w
        return
    }
    set dir [file dirname $f]
    if {![info exists TB($w,gitdir)] || [lindex $TB($w,gitdir) 0] ne $f} {
        if {[catch {exec $::qc::gitExe -C $dir rev-parse --absolute-git-dir 2>@1} gd]} {
            set gd ""
        }
        set TB($w,gitdir) [list $f $gd]
    }
    set gd [lindex $TB($w,gitdir) 1]
    set sig [list $f [expr {$gd eq "" ? "" : [gitHeadSig $gd]}]]
    if {[info exists TB($w,gitsig)] && $TB($w,gitsig) eq $sig} {return}
    set TB($w,gitsig) $sig
    if {$gd eq ""} {gitClear $w; return}
    set hf [gitTmp $w head]
    # fora do HEAD (arquivo novo, não versionado): sem marcas
    if {[catch {
        exec $::qc::gitExe -C $dir show HEAD:./[file tail $f] > $hf 2>@1
    }]} {
        gitClear $w
        return
    }
    set fh [open $hf a+]
    fconfigure $fh -translation binary
    if {[file size $hf] > 0} {
        seek $fh -1 end
        if {[read $fh 1] ne "\n"} {puts -nonewline $fh \n}
    }
    close $fh
    set TB($w,githeadf) $hf
    gitSched $w 0
}

proc qc::gitSched {w {ms 400}} {
    variable TB
    if {![gitOn] || ![info exists TB($w,githeadf)] || $TB($w,githeadf) eq ""} {return}
    if {[info exists TB($w,gitafter)]} {after cancel $TB($w,gitafter)}
    # tclint-disable-next-line command-args
    set TB($w,gitafter) [after $ms [list qc::gitDiff $w]]
}

proc qc::gitDiff {w} {
    variable TB
    unset -nocomplain TB($w,gitafter)
    if {![winfo exists $w] || $TB($w,githeadf) eq ""} {return}
    # um diff por vez; o que chegar no meio roda depois
    if {[info exists TB($w,gitbusy)]} {set TB($w,gitbusy) 1; return}
    set bf [gitTmp $w buf]
    set data [$w get 1.0 end-1c]
    if {[string index $data end] ne "\n"} {append data \n}
    writeFile $bf $data
    if {[catch {
        open |[list $::qc::gitExe diff --no-index --no-color --no-ext-diff -U0 \
            $TB($w,githeadf) $bf 2>@1] r
    } ch]} {return}
    fconfigure $ch -blocking 0
    setEncoding $ch
    set TB($w,gitbusy) 0
    set TB($w,gitout) ""
    chan event $ch readable [list qc::gitDiffRead $w $ch]
}

proc qc::gitDiffRead {w ch} {
    variable TB
    append TB($w,gitout) [read $ch]
    if {![eof $ch]} {return}
    catch {close $ch} ;# o git sai com 1 quando há diferenças
    if {![info exists TB($w,gitbusy)]} {return} ;# aba fechada
    set again $TB($w,gitbusy)
    unset TB($w,gitbusy)
    set out $TB($w,gitout)
    unset TB($w,gitout)
    if {![winfo exists $w]} {return}
    gitParse $w $out
    if {$again} {gitSched $w 0}
}

proc qc::gitParse {w out} {
    variable TB
    set hunks {}
    set cur -1
    foreach ln [split $out \n] {
        if {[regexp {^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@} $ln -> a b c d]} {
            if {$b eq ""} {set b 1}
            if {$d eq ""} {set d 1}
            lappend hunks [list $a $b $c $d {}]
            incr cur
        } elseif {$cur >= 0 && [string index $ln 0] eq "-"} {
            set h [lindex $hunks $cur]
            lset h 4 [list {*}[lindex $h 4] [string range $ln 1 end]]
            lset hunks $cur $h
        }
    }
    set gl {}
    set gd {}
    set k 0
    foreach h $hunks {
        lassign $h a b c d
        if {$d == 0} {
            dict set gd $c $k
        } else {
            for {set n $c} {$n < $c + $d} {incr n} {dict set gl $n $k}
        }
        incr k
    }
    set changed [expr {![info exists TB($w,githunks)] || $TB($w,githunks) ne $hunks}]
    set TB($w,githunks) $hunks
    set TB($w,gitl) $gl
    set TB($w,gitd) $gd
    if {$changed} {
        gitRedraw $w
        variable gitPop
        if {$gitPop(ed) eq $w} {gitPopHide}
    }
}

proc qc::gitMarks {ed} {
    variable TB
    if {![gitOn] || ![info exists TB($ed,gitl)]} {return {{} {}}}
    return [list $TB($ed,gitl) $TB($ed,gitd)]
}

proc qc::gitKind {h} {
    lassign $h a b c d
    expr {$d == 0 ? "del" : ($b == 0 ? "add" : "mod")}
}

# Marca de uma linha no gutter (y = topo, lh = altura da linha).
proc qc::gitDrawLine {gut w n y lh gl gd first} {
    variable C
    set ed [hostEd [winfo parent $gut]]
    if {[dict exists $gl $n]} {
        set h [lindex $::qc::TB($ed,githunks) [dict get $gl $n]]
        set col [expr {[gitKind $h] eq "add" ? $C(gitadd) : $C(gitmod)}]
        $gut create rectangle [expr {$w - 5}] $y [expr {$w - 1}] [expr {$y + $lh}] \
            -fill $col -outline ""
    }
    set k [expr {max(3, $lh / 4)}]
    if {[dict exists $gd $n]} {
        set yb [expr {$y + $lh}]
        $gut create polygon [expr {$w - 7}] [expr {$yb - $k}] [expr {$w - 1}] $yb \
            [expr {$w - 7}] [expr {$yb + $k}] -fill $C(gitdel) -outline ""
    }
    # linhas removidas antes da primeira linha do arquivo
    if {$first && $n == 1 && [dict exists $gd 0]} {
        $gut create polygon [expr {$w - 7}] $y [expr {$w - 1}] $y \
            [expr {$w - 7}] [expr {$y + $k}] -fill $C(gitdel) -outline ""
    }
}

# Trecho sob o ponto (x, y) do gutter g ("" se nenhum): só na faixa da barra.
proc qc::gitHunkAt {g x y} {
    variable TB
    if {$x < [winfo width $g] - 9} {return ""}
    set ed [hostEd [winfo parent $g]]
    if {$ed eq "" || ![info exists TB($ed,gitl)]} {return ""}
    lassign [gitMarks $ed] gl gd
    if {![dict size $gl] && ![dict size $gd]} {return ""}
    set i [$ed index "@0,$y linestart"]
    set n [lindex [split $i .] 0]
    set dl [$ed dlineinfo $i]
    if {$dl eq ""} {return ""}
    set y0 [lindex $dl 1]
    set y1 [expr {$y0 + [lindex $dl 3]}]
    if {[dict exists $gd $n] && $y >= $y1 - 5} {return [dict get $gd $n]}
    if {[dict exists $gd [expr {$n - 1}]] && $y <= $y0 + 4} {return [dict get $gd [expr {$n - 1}]]}
    if {$n == 1 && [dict exists $gd 0] && $y <= $y0 + 5} {return [dict get $gd 0]}
    if {[dict exists $gl $n]} {return [dict get $gl $n]}
    return ""
}

proc qc::gitMotion {g x y} {
    variable gitPop
    set ed [hostEd [winfo parent $g]]
    set h [gitHunkAt $g $x $y]
    after cancel $gitPop(show)
    if {$h eq ""} {
        gitPopSched
        return
    }
    after cancel $gitPop(after)
    if {$gitPop(ed) eq $ed && $gitPop(hunk) eq $h && [winfo exists .gitpop]} {return}
    # tclint-disable-next-line command-args
    set gitPop(show) [after 350 [list qc::gitPopShow $ed $h]]
}

proc qc::gitPopSched {} {
    variable gitPop
    after cancel $gitPop(show)
    after cancel $gitPop(after)
    set gitPop(after) [after 400 qc::gitPopHide]
}

proc qc::gitPopHide {} {
    variable gitPop
    after cancel $gitPop(after)
    after cancel $gitPop(show)
    set gitPop(ed) ""
    set gitPop(hunk) ""
    destroy .gitpop
}

proc qc::gitPopShow {ed k} {
    variable gitPop
    variable C
    variable TB
    gitPopHide
    if {![winfo exists $ed] || ![info exists TB($ed,githunks)]} {return}
    set h [lindex $TB($ed,githunks) $k]
    if {$h eq ""} {return}
    lassign $h a b c d old
    set kind [gitKind $h]
    set gitPop(ed) $ed
    set gitPop(hunk) $k
    set t .gitpop
    toplevel $t -background #555555
    wm withdraw $t
    wm overrideredirect $t 1
    catch {wm attributes $t -type tooltip}
    set f [frame $t.f -background $C(ui)]
    pack $f -padx 1 -pady 1 -fill both -expand 1
    set hd [frame $f.h -background $C(ui)]
    pack $hd -fill x -padx 6 -pady {4 2}
    set what [dict get {
        add "Linhas adicionadas" mod "Versão no HEAD" del "Linhas removidas (HEAD)"
    } $kind]
    if {$b > 0} {
        append what "  ·  [expr {$b == 1 ? "linha $a" : "linhas $a–[expr {$a + $b - 1}]"}]"
    }
    label $hd.l -text $what -background $C(ui) -foreground #9a9a9a -font TkDefaultFont
    pack $hd.l -side left
    foreach {n lb cmd} [list rev Reverter [list qc::gitRevert $ed $k] \
            cp Copiar [list qc::gitCopy $ed $k] \
            df Comparar [list qc::diffHead $ed [expr {max($c, 1)}]]] {
        if {$n eq "cp" && $b == 0} {continue}
        label $hd.$n -text $lb -background $C(ui) -foreground $C(mdlink) \
            -font TkDefaultFont -cursor hand2 -padx 6
        bind $hd.$n <1> $cmd
        pack $hd.$n -side right
    }
    if {$b > 0} {
        set wmax 20
        foreach l $old {set wmax [expr {max($wmax, min(120, [string length $l]))}]}
        set tx [text $f.t -background $C(gitold) -foreground $C(edfg) -font QcMono -bd 0 \
            -highlightthickness 0 -padx 8 -pady 4 -wrap none -cursor arrow \
            -width $wmax -height [expr {min([llength $old], 25)}] \
            -tabs [expr {[lget indent] * [font measure QcMono 0]}]]
        $tx insert end [join $old \n]
        $tx configure -state disabled
        pack $tx -fill both -expand 1
    }
    bind $t <Enter> {after cancel $::qc::gitPop(after)}
    bind $t <Leave> {
        if {[winfo containing %X %Y] eq "" || ![string match .gitpop* [winfo containing %X %Y]]} {
            qc::gitPopSched
        }
    }
    # abaixo do último lado novo do trecho; acima, se não couber
    set last [expr {$d == 0 ? max($c, 1) : $c + $d - 1}]
    set bb [$ed bbox $last.0]
    if {$bb eq ""} {set bb [list 0 0 0 [font metrics QcMono -linespace]]}
    set rx [winfo rootx $ed]
    set ry [expr {[winfo rooty $ed] + [lindex $bb 1] + [lindex $bb 3] + 2}]
    update idletasks
    set th [winfo reqheight $t]
    set tw [winfo reqwidth $t]
    if {$ry + $th > [winfo screenheight $t]} {
        set top [expr {$d == 0 ? $last : $c}]
        set bt [$ed bbox $top.0]
        set yt [expr {$bt eq "" ? 0 : [lindex $bt 1]}]
        set ry [expr {[winfo rooty $ed] + $yt - $th - 2}]
    }
    if {$rx + $tw > [winfo screenwidth $t]} {set rx [expr {max(0, [winfo screenwidth $t] - $tw)}]}
    wm geometry $t +$rx+$ry
    wm deiconify $t
    raise $t
}

proc qc::gitCopy {ed k} {
    set h [lindex $::qc::TB($ed,githunks) $k]
    clipboard clear
    clipboard append [join [lindex $h 4] \n]
    gitPopHide
    set ::qc::status "Código do HEAD copiado"
}

# Volta o trecho k à versão do HEAD (desfazível com Ctrl+Z).
proc qc::gitRevert {ed k} {
    variable TB
    set h [lindex $TB($ed,githunks) $k]
    gitPopHide
    if {$h eq ""} {return}
    lassign $h a b c d old
    activateTab $ed
    set txt [join $old \n]
    set nl [lindex [split [$ed index end-1c] .] 0]
    atomic {
        if {$d == 0} {
            # linhas removidas: volta depois da linha c
            if {$c == 0} {
                $ed insert 1.0 $txt\n
            } elseif {$c >= $nl} {
                $ed insert end-1c \n$txt
            } else {
                $ed insert [expr {$c + 1}].0 $txt\n
            }
        } elseif {$c + $d - 1 >= $nl} {
            # trecho vai até o fim do arquivo (sem \n depois)
            if {$c > 1} {
                $ed delete "[expr {$c - 1}].0 lineend" end-1c
                if {$b > 0} {$ed insert end-1c \n$txt}
            } else {
                $ed delete 1.0 end-1c
                $ed insert 1.0 $txt
            }
        } else {
            $ed delete $c.0 [expr {$c + $d}].0
            if {$b > 0} {$ed insert $c.0 $txt\n}
        }
    }
    $ed mark set insert [expr {max($c, 1)}].0
    $ed see insert
    gitSched $ed 0
    set ::qc::status "Trecho revertido para o HEAD"
}

# ---------------------------------------------------------------------------
# Comparação de duas versões (diff)
# ---------------------------------------------------------------------------
# Janela .dfN com dois lados (L e R) e, no meio, o resultado (M), quando o
# lado direito tem destino e cfg(diffmid) está ligado, ou na resolução de
# conflitos. Com o meio, só ele é editável e as setas dos lados levam os
# trechos para ele. Lado a lado ou um sobre o outro (cfg(difforient)). Cada lado é um widget text com o conteúdo inteiro
# (terminado em \n; ver DF(<top>,X,nl)), números de linha e setas (» «)
# que levam um trecho para o outro lado quando ele é editável. Lado a lado,
# uma faixa entre os dois liga os trechos correspondentes. O diff é o do git
# (diff --no-index entre temporários), refeito em segundo plano a cada
# alteração; as alterações vão para a aba/arquivo de origem com Aplicar.
#   DF(<top>,X,t)     widget text do lado X (L, M ou R)
#   DF(<top>,X,edit)  lado editável
#   DF(<top>,X,tab)   aba de onde veio o texto ("" se nenhuma)
#   DF(<top>,X,file)  arquivo gravado ao aplicar, quando não há aba
#   DF(<top>,X,index) {raiz caminho}: ao aplicar, vai para o index (stage) do git
#   DF(<top>,X,isha)  blob esperado no index ("" se não há); outro = avisa
#   DF(<top>,X,base)  texto da aba/arquivo ao abrir (ou ao aplicar)
#   DF(<top>,X,orig)  conteúdo do widget correspondente a base
#   DF(<top>,X,nl)    base terminava com \n
#   DF(<top>,sides)   os lados: {L R} ou {L M R}
#   DF(<top>,pairs)   os pares comparados: LR, ou LM e MR
#   DF(<top>,hunks,P) trechos do par P: {inícioA nA inícioB nB}; n = 0:
#                     linhas só no outro lado
#   DF(<top>,main)    lado que dá a ordem das diferenças (M ou L)
#   DF(<top>,nav)     diferenças para a navegação (ver dfNav)
#   DF(<top>,merge)   {raiz caminho} na resolução de conflitos
#   DF(<top>,drv)     lado que comanda a rolagem (o último sob o mouse)
#   DF(<top>,cur)     diferença atual, índice em nav (F7 / Shift+F7)
#   DF(<top>,stale)   texto alterado depois do último diff
#   DF(<top>,follow)  {lado linha seguinte} depois do próximo diff: a atual
#                     passa a ser a última antes da linha, ou a seguinte
#   DF(<top>,f*)      busca (Ctrl+F): fon, fpat, fcase, fre, fside, finfo,
#                     fafter e fhits (lista de {chave lado início fim})

namespace eval qc {
    variable DF
    array set DF {}
}

# Repositório do diretório dir: {raiz prefixo} (prefixo = caminho de dir
# dentro do repositório, terminado em /), ou {} fora de um repositório.
proc qc::gitRepo {dir} {
    if {$::qc::gitExe eq "" || ![file isdirectory $dir]} {return {}}
    if {[catch {
        exec $::qc::gitExe -C $dir rev-parse --show-toplevel --show-prefix 2>@1
    } out]} {
        return {}
    }
    set ls [split $out \n]
    return [list [lindex $ls 0] [lindex $ls 1]]
}

# Conteúdo de rev:path (path relativo à raiz): {1 texto}, ou {0 erro}.
proc qc::gitShow {root rev path} {
    if {[catch {
        set ch [open |[list $::qc::gitExe -C $root show $rev:$path 2>@1] r]
        setEncoding $ch
        set data [read $ch]
        close $ch
    } err]} {
        return [list 0 $err]
    }
    return [list 1 $data]
}

# Entrada do arquivo path no index: {modo blob}, {} se não há, ou {conflito}.
proc qc::gitIndexEntry {root path} {
    set out [exec -ignorestderr $::qc::gitExe -C $root --literal-pathspecs \
        ls-files -s -- $path]
    if {$out eq ""} {return {}}
    if {![regexp {^(\d+) ([0-9a-f]+) 0\t[^\n]*$} $out -> mode sha]} {return conflito}
    return [list $mode $sha]
}

# Grava text como o conteúdo de path no index (como um git add desse texto,
# sem mexer no arquivo em disco). Devolve o blob gravado.
proc qc::gitStage {root path text} {
    set git [list $::qc::gitExe -C $root --literal-pathspecs]
    set e [gitIndexEntry $root $path]
    if {$e eq "conflito"} {error "O arquivo está em conflito no index; resolva o conflito antes."}
    set mode [lindex $e 0]
    if {$mode eq "120000"} {error "O arquivo é um link simbólico no git."}
    if {$mode eq ""} {
        set mode [expr {[file executable [file join $root $path]]
            && $::tcl_platform(platform) ne "windows" ? "100755" : "100644"}]
    }
    # os textos são lidos com \n; mantém o fim de linha que está no index
    if {[string match "i/crlf *" [exec -ignorestderr {*}$git ls-files --eol -- $path]]} {
        set text [string map [list \n \r\n] $text]
    }
    set tmp [file join [tmpDir] stage]
    set f [open $tmp w]
    setEncoding $f
    fconfigure $f -translation lf
    puts -nonewline $f $text
    close $f
    set sha [exec -ignorestderr {*}$git hash-object -w --path=$path $tmp]
    exec -ignorestderr {*}$git update-index --add --cacheinfo $mode,$sha,$path
    return $sha
}

# Lado de uma comparação: title, text e, opcionais, edit, tab, file, path
# (nome usado para a largura do Tab), index e isha (ver DF).
proc qc::dfSpec {title text args} {
    return [dict merge [dict create title $title text $text edit 0 tab "" file "" path "" \
        index "" isha ""] $args]
}

proc qc::diffOpen {L R title {M ""} {conf {}}} {
    variable C
    variable cfg
    variable DF
    if {$::qc::gitExe eq ""} {
        set ::qc::status "A comparação usa o git, que não foi encontrado"
        return ""
    }
    set specs [list $L $R $title]
    set merge [expr {$M ne ""}] ;# resolução de conflito: sempre três quadros
    if {!$merge && $cfg(diffmid) && [dict get $R edit]} {
        # o resultado vai para o destino do lado direito
        set M $R
        dict set M title "Resultado"
        dict set M base [dict get $R text]
        lassign [dfChoices [dict get $L text] [dict get $R text]] text conf
        dict set M text $text
    }
    set sides [expr {$M ne "" ? {L M R} : {L R}}]
    set top .df[incr ::qc::tabSeq]
    toplevel $top -background $C(ui)
    wm withdraw $top
    wm title $top "$title  —  qconsole"
    set sw [winfo screenwidth .]
    set sh [winfo screenheight .]
    set gw [expr {min([llength $sides] == 3 ? 2100 : 1500, $sw * 9 / 10)}]
    set gh [expr {min(950, $sh * 8 / 10)}]
    wm geometry $top ${gw}x$gh+[expr {$sw / 20}]+[expr {$sh / 12}]
    wm minsize $top 500 300
    array set DF [list $top,cur -1 $top,nav {} $top,busy {} \
        $top,after "" $top,draw 0 $top,stale 1 $top,again 0 \
        $top,follow "" $top,fon 0 $top,fpat "" $top,fcase 0 $top,fre 0 \
        $top,fside Todos $top,finfo "" $top,fafter "" $top,fhits {} \
        $top,sides $sides $top,specs $specs $top,conf $conf $top,merge "" \
        $top,pairs [expr {$M ne "" ? {LM MR} : "LR"}] \
        $top,main [expr {$M ne "" ? "M" : "L"}]]
    set DF($top,drv) $DF($top,main)
    foreach P $DF($top,pairs) {set DF($top,hunks,$P) {}}
    # cores da faixa entre os lados: {preenchimento contorno} por tipo
    foreach {k col} [list add $C(gitadd) del #c0504d mod $C(gitmod) conf #d08a2e] {
        set DF($top,col,$k) [list [blend $col $C(ui) 0.3] [blend $col $C(ui) 0.8]]
    }
    if {$M ne ""} {
        dict set L edit 0
        dict set R edit 0
        if {[dict exists $M merge]} {set DF($top,merge) [dict get $M merge]}
    }

    set b [ttk::frame $top.bar -padding {6 4}]
    ttk::button $b.prev -text "▲ Anterior" -takefocus 0 -command [list qc::dfGo $top -1]
    ttk::button $b.next -text "▼ Próxima" -takefocus 0 -command [list qc::dfGo $top 1]
    ttk::label $b.n -width [expr {[llength $conf] ? 36 : 22}]
    pack $b.prev $b.next -side left -padx {0 4}
    pack $b.n -side left -padx 8
    ttk::button $b.apply -text "Aplicar" -takefocus 0 -command [list qc::dfApply $top] \
        -state disabled
    ttk::button $b.or -takefocus 0
    ttk::checkbutton $b.ws -text "Ignorar espaços" -takefocus 0 \
        -variable ::qc::cfg(diffws) -command [list qc::dfSched $top 0]
    ttk::button $b.find -text "Localizar" -takefocus 0 -command [list qc::dfFindShow $top]
    pack $b.apply $b.or -side right -padx {4 0}
    if {!$merge && [dict get [lindex $specs 1] edit]} {
        ttk::button $b.mid -takefocus 0 -command [list qc::dfToggleMid $top] \
            -text [expr {$M ne "" ? "Dois quadros" : "Três quadros"}]
        pack $b.mid -side right -padx {4 0}
    }
    pack $b.ws $b.find -side right -padx {4 0}
    if {$M ne "" || [dict get $L edit]} {
        ttk::button $b.toL -text "« Tudo da direita" -takefocus 0 \
            -command [list qc::dfAcceptAll $top R]
        pack $b.toL -side right -padx {4 0}
    }
    if {$M ne "" || [dict get $R edit]} {
        ttk::button $b.toR -text "Tudo da esquerda »" -takefocus 0 \
            -command [list qc::dfAcceptAll $top L]
        pack $b.toR -side right -padx {4 0}
    }
    if {$M eq "" && ![dict get $L edit] && ![dict get $R edit]} {pack forget $b.apply}
    pack $b -side top -fill x
    dfFindBar $top

    foreach X $sides {dfSide $top $X [set $X]}
    foreach P $DF($top,pairs) {
        set cv [dfCanvas $top $P]
        canvas $cv -width 44 -background $C(ui) -highlightthickness 0 -bd 0
        bind $cv <MouseWheel> [list qc::dfWheel $top %D]
        catch {bind $cv <Button-4> [list qc::dfWheel $top 120]}
        catch {bind $cv <Button-5> [list qc::dfWheel $top -120]}
    }
    # trecho de cada conflito no resultado: marcas que acompanham as edições
    set i -1
    foreach c $conf {
        incr i
        set t $DF($top,M,t)
        set m [dict get $c m]
        $t mark set cs$i $m.0
        $t mark gravity cs$i left
        $t mark set ce$i [expr {$m + 1}].0
        $t mark gravity ce$i right
    }
    dfLayout $top $cfg(difforient)

    bind $top <F7> [list qc::dfGo $top 1]
    bind $top <Shift-F7> [list qc::dfGo $top -1]
    bind $top <F3> [list qc::dfFindNext $top 1]
    bind $top <Shift-F3> [list qc::dfFindNext $top 0]
    bind $top <Control-s> [list qc::dfApply $top]
    bind $top <Escape> [list apply {{top} {
        if {$::qc::DF($top,fon)} {qc::dfFindHide $top} else {qc::dfClose $top}
    }} $top]
    bind $top <Destroy> [list apply {{top w} {
        if {$w ne $top} {return}
        after cancel $::qc::DF($top,after)
        after cancel $::qc::DF($top,fafter)
        foreach ch $::qc::DF($top,busy) {catch {close $ch}}
        array unset ::qc::DF $top,*
    }} $top %W]
    wm protocol $top WM_DELETE_WINDOW [list qc::dfClose $top]
    wm deiconify $top
    raise $top
    dfSched $top 0
    focus $DF($top,[expr {$M ne "" ? "M" : [dict get $R edit] ? "R" : "L"}],t)
    return $top
}

# Troca entre dois e três quadros, com os textos atuais da aba/arquivo.
proc qc::dfToggleMid {top} {
    variable DF
    if {![dfAskApply $top]} {return}
    lassign $DF($top,specs) L R title
    set three [expr {"M" in $DF($top,sides)}]
    foreach X {L R} from [list L [expr {$three ? "M" : "R"}]] {
        set text $DF($top,$from,base)
        set tab [dict get [set $X] tab]
        if {$tab ne ""} {set tab [edResolve $tab]}
        if {$tab ne "" && [winfo exists $tab]} {set text [$tab get 1.0 end-1c]}
        dict set $X text $text
        dict set $X isha $DF($top,$from,isha)
    }
    set ::qc::cfg(diffmid) [expr {!$three}]
    destroy $top
    diffOpen $L $R $title
}

proc qc::dfCanvas {top P} {return $top.c[string tolower $P]}

proc qc::dfSide {top X spec} {
    variable C
    variable DF
    set f [ttk::frame $top.[string tolower $X]]
    set ro ""
    if {[dict get $spec index] ne "" && [dict get $spec edit]} {
        # o HEAD não muda: o que for levado para ele vai para o index
        set ro "  (ao aplicar, vai para o index)"
    } elseif {![dict get $spec edit] && "M" ni $DF($top,sides)} {
        set ro "  (somente leitura)"
    }
    ttk::label $f.h -style Head.TLabel -anchor w -text "[dict get $spec title]$ro"
    canvas $f.g -background $C(gutbg) -highlightthickness 0 -bd 0 -width 50
    set id [langForFileAny [dict get $spec path]]
    set ind [expr {$id ne "" ? [lget indent $id] : 4}]
    if {![string is integer -strict $ind]} {set ind 4}
    set t [text $f.t -background $C(edbg) -foreground $C(edfg) \
        -insertbackground $C(caret) -insertwidth 2 -selectbackground $C(sel) \
        -selectforeground {} -inactiveselectbackground $C(sel) \
        -font QcMono -undo 1 -maxundo 0 -autoseparators 1 -wrap none \
        -bd 0 -highlightthickness 0 -padx 6 -pady 4 -tabstyle wordprocessor \
        -tabs [expr {$ind * [font measure QcMono 0]}] \
        -yscrollcommand [list qc::dfYs $top $X] -xscrollcommand [list qc::dfXs $top $X]]
    ttk::scrollbar $f.sy -orient vertical -command [list $t yview]
    ttk::scrollbar $f.sx -orient horizontal -command [list $t xview]
    grid $f.h - - -sticky ew
    grid $f.g $t $f.sy -sticky nsew
    grid x $f.sx x -sticky ew
    grid columnconfigure $f 1 -weight 1
    grid rowconfigure $f 1 -weight 1

    set data [dict get $spec text]
    # base: o texto da origem, quando não é o que se mostra (conflitos)
    set base [expr {[dict exists $spec base] ? [dict get $spec base] : $data}]
    set DF($top,$X,base) $base
    set DF($top,$X,nl) [expr {$base eq "" || [string index $base end] eq "\n"}]
    if {$data ne "" && [string index $data end] ne "\n"} {append data \n}
    $t insert 1.0 $data
    $t edit reset
    $t edit modified 0
    $t mark set insert 1.0
    set DF($top,$X,orig) $data
    set DF($top,$X,t) $t
    set DF($top,$X,edit) [dict get $spec edit]
    set DF($top,$X,tab) [dict get $spec tab]
    set DF($top,$X,file) [dict get $spec file]
    set DF($top,$X,index) [dict get $spec index]
    set DF($top,$X,isha) [dict get $spec isha]
    if {!$DF($top,$X,edit)} {$t configure -state disabled -insertwidth 0}

    $t tag configure dadd -background [blend $C(gitadd) $C(edbg) 0.25]
    $t tag configure ddel -background [blend #c0504d $C(edbg) 0.25]
    $t tag configure dmod -background [blend $C(gitmod) $C(edbg) 0.22]
    $t tag configure wch -background [blend $C(gitmod) $C(edbg) 0.55]
    $t tag configure dconf -background [blend #d08a2e $C(edbg) 0.3]
    $t tag configure found -background $C(found)
    $t tag configure fcur -background #8a6d1f -foreground #ffffff
    $t tag raise sel

    bind $t <Control-f> "[list qc::dfFindShow $top]; break"
    bind $t <Alt-Right> "[list qc::dfSend $top L]; break"
    bind $t <Alt-Left> "[list qc::dfSend $top R]; break"
    bind $t <<Modified>> [list qc::dfModified $top $X]
    bind $t <Configure> [list qc::dfDrawSched $top]
    foreach w [list $t $f.g $f.sy $f.sx] {
        bind $w <Enter> [list set ::qc::DF($top,drv) $X]
    }
    bind $t <FocusIn> [list set ::qc::DF($top,drv) $X]
    bind $t <Control-MouseWheel> {qc::zoom [expr {%D > 0 ? 1 : -1}]; break}
    bind $f.g <MouseWheel> [list qc::dfWheel $top %D $X]
    catch {bind $f.g <Button-4> [list qc::dfWheel $top 120 $X]}
    catch {bind $f.g <Button-5> [list qc::dfWheel $top -120 $X]}
}

proc qc::dfWheel {top d {X ""}} {
    if {$X ne ""} {set ::qc::DF($top,drv) $X}
    $::qc::DF($top,$::qc::DF($top,drv),t) yview scroll [expr {$d > 0 ? -3 : 3}] units
}

# Lado a lado (horizontal) ou um sobre o outro (vertical).
proc qc::dfLayout {top orient} {
    variable DF
    if {$orient ni {horizontal vertical}} {set orient horizontal}
    set ::qc::cfg(difforient) $orient
    if {[winfo exists $top.pw]} {
        foreach p [$top.pw panes] {$top.pw forget $p}
        destroy $top.pw
    }
    ttk::panedwindow $top.pw -orient $orient
    lower $top.pw
    set hor [expr {$orient eq "horizontal"}]
    set n [llength $DF($top,sides)]
    foreach X $DF($top,sides) P [concat [list ""] $DF($top,pairs)] {
        if {$P ne "" && $hor} {$top.pw add [dfCanvas $top $P] -weight 0}
        $top.pw add $top.[string tolower $X] -weight 1
    }
    pack $top.pw -side top -fill both -expand 1
    $top.bar.or configure -text [expr {$hor ? "⇅ Um sobre o outro" : "⇆ Lado a lado"}] \
        -command [list qc::dfLayout $top [expr {$hor ? "vertical" : "horizontal"}]]
    update idletasks
    if {$hor} {
        set w [expr {([winfo width $top.pw] - 44 * ($n - 1)) / $n}]
        if {$w > 50} {
            for {set i 0} {$i < $n - 1} {incr i} {
                set x [expr {$w * ($i + 1) + 44 * $i}]
                catch {$top.pw sashpos [expr {2 * $i}] $x}
                catch {$top.pw sashpos [expr {2 * $i + 1}] [expr {$x + 44}]}
            }
        }
    } else {
        set h [expr {[winfo height $top.pw] / $n}]
        if {$h > 50} {
            for {set i 1} {$i < $n} {incr i} {
                catch {$top.pw sashpos [expr {$i - 1}] [expr {$h * $i}]}
            }
        }
    }
    dfDrawSched $top
}

proc qc::dfCmd {} {
    set cmd [list $::qc::gitExe diff --no-index --no-color --no-ext-diff -U0 \
        --diff-algorithm=histogram]
    return $cmd
}

proc qc::dfModified {top X} {
    set t $::qc::DF($top,$X,t)
    if {![$t edit modified]} {return}
    $t edit modified 0
    set ::qc::DF($top,stale) 1
    dfSched $top
}

proc qc::dfSched {top {ms 300}} {
    variable DF
    if {![info exists DF($top,after)]} {return}
    set DF($top,stale) 1
    after cancel $DF($top,after)
    # tclint-disable-next-line command-args
    set DF($top,after) [after $ms [list qc::dfDiff $top]]
}

# Compara os pares de lados vizinhos, um git para cada par, ao mesmo tempo.
proc qc::dfDiff {top} {
    variable DF
    if {![info exists DF($top,after)]} {return}
    set DF($top,after) ""
    if {[llength $DF($top,busy)]} {set DF($top,again) 1; return}
    set n [string trimleft $top .]
    foreach X $DF($top,sides) {
        set file($X) [file join [tmpDir] $n.$X]
        writeFile $file($X) [$DF($top,$X,t) get 1.0 end-1c]
    }
    set cmd [dfCmd]
    if {$::qc::cfg(diffws)} {lappend cmd -w}
    set DF($top,again) 0
    foreach P $DF($top,pairs) {
        set DF($top,out,$P) ""
        lassign [split $P ""] A B
        if {[catch {open |[list {*}$cmd $file($A) $file($B) 2>@1] r} ch]} {
            set ::qc::status "Erro ao comparar: $ch"
            foreach c $DF($top,busy) {catch {close $c}}
            set DF($top,busy) {}
            return
        }
        fconfigure $ch -blocking 0
        setEncoding $ch
        lappend DF($top,busy) $ch
        chan event $ch readable [list qc::dfRead $top $ch $P]
    }
}

proc qc::dfRead {top ch P} {
    variable DF
    if {![info exists DF($top,busy)]} {catch {close $ch}; return}
    append DF($top,out,$P) [read $ch]
    if {![eof $ch]} {return}
    catch {close $ch} ;# o git sai com 1 quando há diferenças
    set DF($top,busy) [lsearch -all -inline -exact -not $DF($top,busy) $ch]
    if {[llength $DF($top,busy)]} {return}
    if {$DF($top,again)} {
        dfSched $top 0
        return
    }
    foreach P $DF($top,pairs) {set DF($top,hunks,$P) [dfHunks $DF($top,out,$P)]}
    dfParse $top
}

# Trechos de uma saída do git diff -U0: {inícioA nA inícioB nB}.
proc qc::dfHunks {out} {
    set hunks {}
    foreach ln [split $out \n] {
        if {[regexp {^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@} $ln -> a b c d]} {
            if {$b eq ""} {set b 1}
            if {$d eq ""} {set d 1}
            # n = 0: o git dá a linha anterior ao ponto de inserção
            if {$b == 0} {incr a}
            if {$d == 0} {incr c}
            lappend hunks [list $a $b $c $d]
        }
    }
    return $hunks
}

# Trechos entre dois textos, na hora.
proc qc::dfHunksOf {a b} {
    set files {}
    foreach n {a b} {
        lappend files [file join [tmpDir] merge.$n]
        writeFile [lindex $files end] [set $n]
    }
    set ch [open |[list {*}[dfCmd] {*}$files 2>@1] r]
    setEncoding $ch
    set out [read $ch]
    catch {close $ch}
    return [dfHunks $out]
}

# {início n} do trecho h do par P no lado X.
proc qc::dfRange {P h X} {
    if {[string index $P 0] eq $X} {return [lrange $h 0 1]}
    return [lrange $h 2 3]
}

# Tipo do trecho: add (linhas só no lado mais novo ou só no resultado), del
# (só na origem) ou mod.
proc qc::dfKind {P h} {
    lassign $h a b c d
    if {$b && $d} {return mod}
    return [expr {($b == 0) == ($P ne "MR") ? "add" : "del"}]
}

# Diferenças para a navegação: {início fim {{par k} ...}} em linhas do lado
# principal (o resultado, ou o esquerdo com dois quadros); com três, os
# trechos dos dois pares que se tocam no resultado contam como uma só.
proc qc::dfNav {top} {
    variable DF
    set X $DF($top,main)
    set all {}
    foreach P $DF($top,pairs) {
        set k 0
        foreach h $DF($top,hunks,$P) {
            lassign [dfRange $P $h $X] s n
            lappend all [list $s [expr {$s + $n}] $P $k]
            incr k
        }
    }
    set nav {}
    set items {}
    foreach it [lsort -integer -index 0 [lsort -integer -index 1 $all]] {
        lassign $it s e P k
        if {[llength $items] && $s <= $ge} {
            set ge [expr {max($ge, $e)}]
        } else {
            if {[llength $items]} {lappend nav [list $gs $ge $items]}
            set gs $s
            set ge $e
            set items {}
        }
        lappend items [list $P $k]
    }
    if {[llength $items]} {lappend nav [list $gs $ge $items]}
    return $nav
}

# Linha em que a diferença g começa no lado X.
proc qc::dfNavAt {top g X} {
    variable DF
    lassign $g s e items
    foreach it $items {
        lassign $it P k
        if {[string first $X $P] >= 0} {
            return [lindex [dfRange $P [lindex $DF($top,hunks,$P) $k] $X] 0]
        }
    }
    return [expr {int([dfMap $top $DF($top,main) $X $s])}]
}

# Diffs prontos: refaz as diferenças, as cores e a posição.
proc qc::dfParse {top} {
    variable DF
    set nav [dfNav $top]
    set DF($top,nav) $nav
    set DF($top,stale) [expr {$DF($top,after) ne ""}]
    set n [llength $nav]
    set cur [expr {min($DF($top,cur), $n - 1)}]
    set show 0
    if {[info exists DF($top,goto)]} {
        # pedido de fora: a diferença na linha line do lado X
        lassign $DF($top,goto) X line
        unset DF($top,goto)
        set line [expr {int([dfMap $top $X $DF($top,main) $line])}]
        set k 0
        foreach g $nav {
            if {[lindex $g 1] >= $line} {break}
            incr k
        }
        if {$k < $n} {
            set cur $k
            set show 1
        }
    } elseif {[llength $DF($top,follow)]} {
        # depois de levar um trecho: fica nele ou (next) passa ao seguinte
        lassign $DF($top,follow) X line next
        set cur -1
        foreach g $nav {
            if {[dfNavAt $top $g $X] > $line} {break}
            incr cur
        }
        if {$next} {
            set cur [expr {min($cur + 1, $n - 1)}]
            set show [expr {$n > 0}]
        }
    } elseif {$cur < 0 && $n && $DF($top,cur) != -2} {
        # primeira vez: vai para a primeira diferença
        set cur 0
        set show 1
    }
    set DF($top,follow) ""
    # -2: antes da primeira, mas sem voltar a ela sozinho
    set DF($top,cur) [expr {$cur < 0 && $n ? -2 : $cur}]
    dfRender $top
    if {$show} {dfShow $top $cur}
}

proc qc::dfRender {top} {
    variable DF
    foreach X $DF($top,sides) {
        foreach g {dadd ddel dmod dconf wch} {$DF($top,$X,t) tag remove $g 1.0 end}
    }
    set confs [dfConfs $top]
    foreach P $DF($top,pairs) {
        lassign [split $P ""] A B
        set ta $DF($top,$A,t)
        set tb $DF($top,$B,t)
        foreach h $DF($top,hunks,$P) {
            lassign $h a b c d
            set tag d[dfKind $P $h]
            if {$b} {$ta tag add $tag $a.0 [expr {$a + $b}].0}
            if {$d} {$tb tag add $tag $c.0 [expr {$c + $d}].0}
            if {$b && $d && [dfInConf $confs $P $h] < 0} {
                for {set i 0} {$i < min($b, $d, 300)} {incr i} {
                    dfWords $ta [expr {$a + $i}] $tb [expr {$c + $i}]
                }
            }
        }
    }
    foreach c $confs {
        if {![dict get $c open]} {continue}
        foreach X {L M R} {
            lassign [dict get $c $X] s n
            if {$n} {$DF($top,$X,t) tag add dconf $s.0 [expr {$s + $n}].0}
        }
    }
    if {$DF($top,fon)} {dfFindMark $top}
    dfStatus $top
    dfDrawSched $top
}

# --- conflitos --------------------------------------------------------------
# DF(<top>,conf): por conflito, um dict com ours e theirs (texto dos lados),
# block (o que vale enquanto pendente: o trecho com os marcadores do git ou,
# numa comparação sem conflitos, o texto atual), ph (a linha que ocupa o lugar
# dele no resultado enquanto está pendente), m (linha dela ao abrir), L e R
# ({início n} nos lados, que não mudam). O trecho no resultado fica entre as
# marcas cs<i> e ce<i>. O estado sai do próprio texto (vale com desfazer).

# Situação dos conflitos: dicts com L, M e R ({início n}), open (pendente) e
# actL/actR: o que a seta daquele lado faz (set = põe no lugar, add =
# acrescenta depois do outro, "" = já está lá).
proc qc::dfConfs {top} {
    variable DF
    set out {}
    set i 0
    foreach c $DF($top,conf) {
        set t $DF($top,M,t)
        set s [lindex [split [$t index cs$i] .] 0]
        set e [lindex [split [$t index ce$i] .] 0]
        set txt [$t get cs$i ce$i]
        set o [dict get $c ours]
        set h [dict get $c theirs]
        lassign {set set} al ar
        # pendente enquanto a linha dele estiver lá, mesmo com texto em volta
        set p [string first [dict get $c ph] $txt]
        if {$p >= 0} {
            incr s [regexp -all \n [string range $txt 0 $p-1]]
            set e [expr {$s + 1}]
        } elseif {$txt eq $o} {
            lassign {"" add} al ar
        } elseif {$txt eq $h} {
            lassign {add ""} al ar
        } elseif {$txt in [list $o$h $h$o]} {
            lassign {"" ""} al ar
        }
        lappend out [dict create L [dict get $c L] R [dict get $c R] \
            M [list $s [expr {$e - $s}]] open [expr {$p >= 0}] \
            actL $al actR $ar]
        incr i
    }
    return $out
}

# Índice do conflito que o trecho h do par P toca no resultado, ou -1.
proc qc::dfInConf {confs P h} {
    if {![llength $confs]} {return -1}
    lassign [dfRange $P $h M] s n
    set i 0
    foreach c $confs {
        lassign [dict get $c M] cs cn
        if {$cs > $s + $n} {break}
        if {$s <= $cs + $cn} {return $i}
        incr i
    }
    return -1
}

# Edição {início n texto} que leva o lado X do conflito i para o resultado.
proc qc::dfConfEdit {top i X act} {
    variable DF
    set c [lindex $DF($top,conf) $i]
    lassign [dict get [lindex [dfConfs $top] $i] M] s n
    set txt [dict get $c [expr {$X eq "L" ? "ours" : "theirs"}]]
    if {$act eq "add"} {return [list [expr {$s + $n}] 0 $txt]}
    return [list $s $n $txt]
}

proc qc::dfConfAccept {top i X} {
    variable DF
    set act [dict get [lindex [dfConfs $top] $i] act$X]
    if {$act eq ""} {return}
    set ed [dfConfEdit $top $i $X $act]
    set DF($top,follow) [list M [dfAfter $ed] 0]
    dfEdit $top M [list $ed]
}

# Texto do resultado; os conflitos pendentes voltam a ser o block deles.
proc qc::dfResult {top} {
    variable DF
    set t $DF($top,M,t)
    set out ""
    set p 1
    foreach c $DF($top,conf) st [dfConfs $top] {
        if {![dict get $st open]} {continue}
        set s [lindex [dict get $st M] 0]
        append out [$t get $p.0 $s.0] [dict get $c block]
        set p [expr {$s + 1}]
    }
    append out [$t get $p.0 end-1c]
    return $out
}

# Resultado inicial de uma comparação sem conflitos: o que é comum aos dois
# textos, com cada diferença pendente (como um conflito). As que ficarem sem
# escolha valem o texto da direita, o atual. Devolve {resultado conflitos}.
proc qc::dfChoices {L R} {
    foreach X {L R} {
        if {[set $X] ne "" && [string index [set $X] end] ne "\n"} {append $X \n}
    }
    set hunks [dfHunksOf $L $R]
    # diferenças demais: escolher uma a uma não ajuda; começa como a direita
    if {[llength $hunks] > 500} {return [list $R {}]}
    set ll [split $L \n]
    set rl [split $R \n]
    set m {}
    set conf {}
    set p 1 ;# próxima linha da direita a copiar
    foreach h $hunks {
        lassign $h a b c d
        lappend m {*}[lrange $rl $p-1 $c-2]
        set ph "⚠ diferença [expr {[llength $conf] + 1}]: use » ou «, ou escreva aqui o resultado"
        set ours [join [concat [lrange $ll $a-1 [expr {$a + $b - 2}]] [list ""]] \n]
        set theirs [join [concat [lrange $rl $c-1 [expr {$c + $d - 2}]] [list ""]] \n]
        lappend conf [dict create block $theirs ph $ph\n m [expr {[llength $m] + 1}] \
            ours $ours theirs $theirs L [list $a $b] R [list $c $d]]
        lappend m $ph
        set p [expr {$c + $d}]
    }
    lappend m {*}[lrange $rl $p-1 end]
    return [list [join $m \n] $conf]
}

# Separa um texto com marcadores de conflito do git: {resultado conflitos
# rótuloL rótuloR textoL textoR}; L e R são as versões dos lados, para achar
# o trecho de cada conflito nelas (textoL e textoR: as tiradas do próprio
# texto, para quando o git não as tem mais). Sem marcadores (ou incompletos): {}.
proc qc::dfMarkers {text {L ""} {R ""}} {
    if {[string index $text end] eq "\n"} {set text [string range $text 0 end-1]}
    foreach v {m o h conf} {set $v {}} ;# linhas do resultado e de cada lado
    set st ""
    set labels {}
    foreach ln [split $text \n] {
        if {$st ne ""} {append block $ln \n}
        if {$st eq "" && [regexp {^<{7}(?: (.*))?$} $ln -> lab]} {
            set st ours
            set block $ln\n
            set ours {}
            set theirs {}
            if {![llength $labels]} {lappend labels $lab}
        } elseif {$st eq "ours" && [regexp {^\|{7}(?: |$)} $ln]} {
            set st base
        } elseif {$st in {ours base} && $ln eq "======="} {
            set st theirs
        } elseif {$st eq "theirs" && [regexp {^>{7}(?: (.*))?$} $ln -> lab]} {
            if {[llength $labels] == 1} {lappend labels $lab}
            set st ""
            set ph "⚠ conflito [expr {[llength $conf] + 1}]: use » ou «, ou escreva aqui o resultado"
            lappend conf [dict create block $block ph $ph\n m [expr {[llength $m] + 1}] \
                ours [join [concat $ours [list ""]] \n] theirs [join [concat $theirs [list ""]] \n] \
                L [list [expr {[llength $o] + 1}] [llength $ours]] \
                R [list [expr {[llength $h] + 1}] [llength $theirs]]]
            lappend m $ph
            lappend o {*}$ours
            lappend h {*}$theirs
        } elseif {$st eq ""} {
            foreach v {m o h} {lappend $v $ln}
        } elseif {$st in {ours theirs}} {
            lappend $st $ln
        }
    }
    if {$st ne "" || ![llength $conf]} {return {}}
    foreach X {L R} v {o h} {
        set hunks [dfHunksOf [join [set $v] \n]\n [set $X]]
        set conf [lmap c $conf {
            lassign [dict get $c $X] s n
            dict set c $X [list [expr {int([dfMapHunks $hunks 1 $s])}] $n]
        }]
    }
    return [list [join $m \n]\n $conf {*}$labels [join $o \n]\n [join $h \n]\n]
}

# Comparar um arquivo com conflitos levaria os marcadores do git junto com o
# código: se text (da aba w) os tem e o outro lado não, abre a resolução dos
# conflitos no lugar da comparação e devolve 1.
proc qc::mergeFirst {w text other} {
    if {![llength [dfMarkers $text]] || [llength [dfMarkers $other]]} {return 0}
    mergeResolve $w
    set ::qc::status "O arquivo tem conflitos: resolva-os antes de comparar"
    return 1
}

# Resolve os conflitos do arquivo da aba w (padrão: a ativa); se ele não
# está em conflito, oferece os que estão.
proc qc::mergeResolve {{w ""}} {
    variable TB
    if {$w eq ""} {set w $::qc::ed}
    set f $TB($w,file)
    set repo [gitRepo [expr {$f ne "" ? [file dirname $f] : $::qc::cfg(folder)}]]
    if {![llength $repo]} {
        set ::qc::status "Não é um repositório git"
        return
    }
    lassign $repo root prefix
    set rel $prefix[file tail $f]
    set text [$w get 1.0 end-1c]
    set inIndex [expr {$f ne "" && [gitIndexEntry $root $rel] eq "conflito"}]
    set mk [expr {$f ne "" && !$inIndex ? [dfMarkers $text] : ""}]
    if {!$inIndex && ![llength $mk]} {
        set files [split [string trimright [exec -ignorestderr $::qc::gitExe -C $root \
            diff --name-only -z --diff-filter=U] \0] \0]
        if {![llength $files]} {
            set ::qc::status "Nenhum arquivo em conflito"
            return
        }
        if {[llength $files] == 1} {return [mergeOpen $root [lindex $files 0]]}
        destroy .mconf
        menu .mconf -tearoff 0
        foreach p $files {.mconf add command -label $p -command [list qc::mergeOpen $root $p]}
        tk_popup .mconf [expr {[winfo rootx .] + 200}] [expr {[winfo rooty .] + 120}]
        return
    }
    foreach X {L R} n {2 3} {
        if {!$inIndex} {
            # o git não tem mais os lados: saem dos marcadores
            set $X [lindex $mk [expr {$n + 2}]]
            continue
        }
        lassign [gitShow $root :$n $rel] ok $X
        if {!$ok} {
            set $X ""
            set none($X) 1
        }
        if {[set $X] ne "" && [string index [set $X] end] ne "\n"} {append $X \n}
    }
    set tail [file tail $f]
    # sem marcadores: já foi editado à mão; o resultado começa como está
    lassign [dfMarkers $text $L $R] m conf labL labR
    if {$conf eq ""} {set m $text}
    set specs {}
    foreach X {L R} lab [list $labL $labR] who {"nosso" "deles"} {
        set title "[expr {$lab eq "" ? $tail : $lab}]  ($who)"
        if {[info exists none($X)]} {append title " — não existe neste lado"}
        lappend specs [dfSpec $title [set $X] path $f]
    }
    set M [dfSpec "Resultado — $tail" $m edit 1 tab $w path $f base $text merge [list $root $rel]]
    return [diffOpen {*}$specs "Conflitos: $tail" $M $conf]
}

proc qc::mergeOpen {root rel} {
    set p [file normalize [file join $root $rel]]
    if {![file isfile $p]} {
        set ::qc::status "O arquivo não existe mais no disco: $rel"
        return
    }
    openFile $p
    set w [tabForFile $p]
    if {$w ne ""} {return [mergeResolve $w]}
}

# Dentro de duas linhas alteradas, destaca o trecho que difere (do primeiro
# ao último caractere diferente, estendido até os limites das palavras).
proc qc::dfWords {L l R r} {
    set s1 [$L get $l.0 "$l.0 lineend"]
    set s2 [$R get $r.0 "$r.0 lineend"]
    set n1 [string length $s1]
    set n2 [string length $s2]
    if {$n1 > 2000 || $n2 > 2000 || $s1 eq $s2} {return}
    set m [expr {min($n1, $n2)}]
    set p 0
    while {$p < $m && [string index $s1 $p] eq [string index $s2 $p]} {incr p}
    set q 0
    while {$q < $m - $p && [string index $s1 end-$q] eq [string index $s2 end-$q]} {incr q}
    # linha toda diferente: o fundo da linha já basta
    if {$p == 0 && $q == 0} {return}
    while {$p > 0 && [string is wordchar [string index $s1 [expr {$p - 1}]]]} {incr p -1}
    while {$q > 0 && [string is wordchar [string index $s1 end-[expr {$q - 1}]]]
           && [string is wordchar [string index $s2 end-[expr {$q - 1}]]]} {incr q -1}
    if {$n1 - $q > $p} {$L tag add wch $l.$p $l.[expr {$n1 - $q}]}
    if {$n2 - $q > $p} {$R tag add wch $r.$p $r.[expr {$n2 - $q}]}
}

proc qc::dfDirty {top} {
    variable DF
    foreach X $DF($top,sides) {
        if {$DF($top,$X,edit) && [$DF($top,$X,t) get 1.0 end-1c] ne $DF($top,$X,orig)} {return 1}
    }
    return 0
}

proc qc::dfPending {top} {
    set n 0
    foreach c [dfConfs $top] {incr n [dict get $c open]}
    return $n
}

proc qc::dfStatus {top} {
    variable DF
    set n [llength $DF($top,nav)]
    set k $DF($top,cur)
    if {$n == 0} {
        set msg "Sem diferenças"
    } elseif {$k >= 0} {
        set msg "Diferença [expr {$k + 1}] de $n"
    } else {
        set msg "$n diferença[expr {$n > 1 ? "s" : ""}]"
    }
    if {[llength $DF($top,conf)]} {
        set p [dfPending $top]
        if {[llength $DF($top,merge)]} {
            append msg "  ·  [expr {$p ? "$p conflito(s) pendente(s)" : "conflitos resolvidos"}]"
        } else {
            append msg "  ·  [expr {$p ? "$p sem escolha" : "tudo escolhido"}]"
        }
    }
    $top.bar.n configure -text $msg
    $top.bar.apply configure -state [expr {[dfDirty $top] ? "normal" : "disabled"}]
}

# --- rolagem ----------------------------------------------------------------

proc qc::dfYs {top X args} {
    variable DF
    if {![info exists DF($top,$X,t)]} {return}
    $top.[string tolower $X].sy set {*}$args
    if {$DF($top,drv) eq $X} {dfSync $top $X}
    dfDrawSched $top
}

proc qc::dfXs {top X args} {
    variable DF
    if {![info exists DF($top,$X,t)]} {return}
    $top.[string tolower $X].sx set {*}$args
    if {$DF($top,drv) ne $X} {return}
    foreach O $DF($top,sides) {
        if {$O ne $X && [info exists DF($top,$O,t)]} {
            $DF($top,$O,t) xview moveto [lindex $args 0]
        }
    }
}

# Linha (fracionária) do lado X -> linha correspondente do lado Y.
proc qc::dfMap {top X Y x} {
    variable DF
    if {$X eq $Y} {return $x}
    if {[info exists DF($top,hunks,$X$Y)]} {return [dfMapHunks $DF($top,hunks,$X$Y) 1 $x]}
    if {[info exists DF($top,hunks,$Y$X)]} {return [dfMapHunks $DF($top,hunks,$Y$X) 0 $x]}
    # esquerda <-> direita, com três quadros: passa pelo resultado
    return [dfMap $top M $Y [dfMap $top $X M $x]]
}

proc qc::dfMapHunks {hunks fwd x} {
    set off 0
    foreach h $hunks {
        if {$fwd} {lassign $h s1 n1 s2 n2} else {lassign $h s2 n2 s1 n1}
        if {$x < $s1} {return [expr {$x + $off}]}
        if {$x < $s1 + $n1} {return [expr {$s2 + ($x - $s1) * double($n2) / $n1}]}
        set off [expr {$s2 + $n2 - $s1 - $n1}]
    }
    return [expr {$x + $off}]
}

# Os outros lados acompanham a rolagem do lado X.
proc qc::dfSync {top X} {
    variable DF
    set t $DF($top,$X,t)
    set i [$t index @0,0]
    set ln [lindex [split $i .] 0]
    set frac 0.0
    set dl [$t dlineinfo $i]
    if {$dl ne "" && [lindex $dl 3] > 0} {
        set frac [expr {max(0.0, min(1.0, double(4 - [lindex $dl 1]) / [lindex $dl 3]))}]
    }
    foreach O $DF($top,sides) {
        if {$O eq $X || ![info exists DF($top,$O,t)]} {continue}
        set o $DF($top,$O,t)
        if {[lindex [$t yview] 0] <= 0} {
            $o yview moveto 0
            continue
        }
        set m [dfMap $top $X $O [expr {$ln + $frac}]]
        set mi [expr {int(floor($m))}]
        set mf [expr {$m - $mi}]
        if {$mi < 1} {
            set mi 1
            set mf 0
        }
        $o yview $mi.0
        if {$mf > 0} {
            set dl [$o dlineinfo $mi.0]
            if {$dl ne ""} {$o yview scroll [expr {int($mf * [lindex $dl 3])}] pixels}
        }
    }
}

# --- desenho: números de linha, setas e ligações ---------------------------

proc qc::dfDrawSched {top} {
    variable DF
    if {![info exists DF($top,draw)] || $DF($top,draw)} {return}
    set DF($top,draw) 1
    # tclint-disable-next-line command-args
    after idle [list qc::dfDraw $top]
}

proc qc::dfDraw {top} {
    variable DF
    if {![winfo exists $top] || ![info exists DF($top,draw)]} {return}
    set DF($top,draw) 0
    set confs [dfConfs $top]
    foreach X $DF($top,sides) {dfGutter $top $X $confs}
    foreach P $DF($top,pairs) {dfConn $top $P $confs}
}

# Primeira e última linha à vista no widget t.
proc qc::dfVisible {t} {
    list [lindex [split [$t index @0,0] .] 0] \
        [lindex [split [$t index @0,[winfo height $t]] .] 0]
}

# y do topo da linha no widget t (fora da vista: logo acima ou abaixo).
proc qc::dfY {t line} {
    set dl [$t dlineinfo $line.0]
    if {$dl ne ""} {return [lindex $dl 1]}
    set top [lindex [split [$t index @0,0] .] 0]
    if {$line <= $top} {return -4}
    return [expr {[winfo height $t] + 4}]
}

proc qc::dfGutter {top X confs} {
    variable DF
    variable C
    set t $DF($top,$X,t)
    set g [winfo parent $t].g
    $g delete all
    set n [expr {[lindex [split [$t index end-1c] .] 0] - 1}]
    if {[$t get end-2c] ne "\n"} {incr n}
    set w [expr {[font measure QcMono [string repeat 9 [expr {max(3, [string length $n])}]]] + 24}]
    if {[$g cget -width] != $w} {$g configure -width $w}
    set H [winfo height $t]
    set lh [font metrics QcMono -linespace]
    set ln [lindex [split [$t index @0,0] .] 0]
    while {$ln <= $n} {
        set dl [$t dlineinfo $ln.0]
        if {$dl eq ""} {break}
        $g create text [expr {$w - 16}] [lindex $dl 1] -anchor ne -text $ln \
            -font QcMono -fill $C(gutfg)
        incr ln
    }
    lassign [dfVisible $t] v0 v1
    set cur [lindex $DF($top,nav) [expr {max(-1, $DF($top,cur))}] 2]
    set arrow [expr {$X eq "L" ? "»" : "«"}]
    foreach P $DF($top,pairs) {
        if {[string first $X $P] < 0} {continue}
        set O [string trim $P $X]
        set k -1
        foreach h $DF($top,hunks,$P) {
            incr k
            lassign [dfRange $P $h $X] s cnt
            if {$s + $cnt < $v0 || $s > $v1 + 1} {continue}
            set y0 [dfY $t $s]
            set y1 [expr {$cnt ? [dfY $t [expr {$s + $cnt}]] : $y0}]
            if {$y1 < -4 || $y0 > $H + 4} {continue}
            # trecho atual: barra à esquerda
            if {[list $P $k] in $cur} {
                $g create rectangle 0 $y0 3 [expr {max($y1, $y0 + 2)}] -fill $C(accent) -outline ""
            }
            # linhas só do outro lado: um traço no ponto correspondente
            if {!$cnt} {
                $g create line 0 $y0 $w $y0 -fill [lindex $DF($top,col,[dfKind $P $h]) 1]
            }
            if {$DF($top,$O,edit) && [dfInConf $confs $P $h] < 0} {
                set ya [expr {max($y0, 0) + $lh / 2}]
                $g create text [expr {$w - 7}] $ya -anchor center -text $arrow \
                    -fill $C(edfg) -font QcMonoB -tags [list arr h$P$k]
                $g bind h$P$k <1> [list qc::dfAccept $top $P $k $X]
            }
        }
    }
    set i -1
    foreach c $confs {
        incr i
        lassign [dict get $c $X] s cnt
        if {$s + $cnt < $v0 || $s > $v1 + 1} {continue}
        set y0 [dfY $t $s]
        set y1 [expr {$cnt ? [dfY $t [expr {$s + $cnt}]] : $y0}]
        if {$y1 < -4 || $y0 > $H + 4} {continue}
        set col [lindex $DF($top,col,conf) 1]
        if {[dict get $c open]} {
            $g create rectangle [expr {$w - 2}] $y0 $w [expr {max($y1, $y0 + 2)}] -fill $col -outline ""
        }
        if {$X eq "M" || [dict get $c act$X] eq ""} {continue}
        $g create text [expr {$w - 8}] [expr {max($y0, 0) + $lh / 2}] -anchor center \
            -text [expr {[dict get $c act$X] eq "add" ? "+" : $arrow}] -fill $col -font QcMonoB \
            -tags [list arr c$i]
        $g bind c$i <1> [list qc::dfConfAccept $top $i $X]
    }
    $g bind arr <Enter> [list $g configure -cursor hand2]
    $g bind arr <Leave> [list $g configure -cursor {}]
}

# Faixa entre dois lados vizinhos: liga cada trecho ao correspondente.
proc qc::dfConn {top P confs} {
    variable DF
    set cv [dfCanvas $top $P]
    $cv delete all
    if {![winfo ismapped $cv]} {return}
    lassign [split $P ""] A B
    set L $DF($top,$A,t)
    set R $DF($top,$B,t)
    set W [winfo width $cv]
    set H [winfo height $cv]
    set dl [expr {[winfo rooty $L] - [winfo rooty $cv]}]
    set dr [expr {[winfo rooty $R] - [winfo rooty $cv]}]
    lassign [dfVisible $L] l0 l1
    lassign [dfVisible $R] r0 r1
    foreach h $DF($top,hunks,$P) {
        lassign $h a b c d
        # fora da vista nos dois lados
        if {($a + $b < $l0 && $c + $d < $r0) || ($a > $l1 && $c > $r1)} {continue}
        set y0 [expr {[dfY $L $a] + $dl}]
        set y1 [expr {($b ? [dfY $L [expr {$a + $b}]] : [dfY $L $a]) + $dl}]
        set z0 [expr {[dfY $R $c] + $dr}]
        set z1 [expr {($d ? [dfY $R [expr {$c + $d}]] : [dfY $R $c]) + $dr}]
        if {max($y1, $z1) < 0 || min($y0, $z0) > $H} {continue}
        set kind [dfKind $P $h]
        set i [dfInConf $confs $P $h]
        if {$i >= 0 && [dict get [lindex $confs $i] open]} {set kind conf}
        lassign $DF($top,col,$kind) fill out
        $cv create polygon 0 $y0 $W $z0 $W $z1 0 $y1 -fill $fill -outline $out
    }
}

# --- navegação e ações ---------------------------------------------------

proc qc::dfGo {top dir} {
    variable DF
    set n [llength $DF($top,nav)]
    if {!$n} {return}
    set k [expr {max(-1, $DF($top,cur)) + $dir}]
    if {$k < 0 || $k >= $n} {
        set ::qc::status [expr {$k < 0 ? "Primeira diferença" : "Última diferença"}]
        return
    }
    set DF($top,cur) $k
    dfShow $top $k
}

proc qc::dfShow {top k} {
    variable DF
    set g [lindex $DF($top,nav) $k]
    set X $DF($top,main)
    set DF($top,drv) $X
    $DF($top,$X,t) yview [expr {max(1, [lindex $g 0] - 4)}].0
    dfSync $top $X
    foreach O $DF($top,sides) {$DF($top,$O,t) mark set insert [dfNavAt $top $g $O].0}
    dfStatus $top
    dfDrawSched $top
}

# Aplica as edições {início n texto} ao lado O, de baixo para cima e como uma
# só para o desfazer.
proc qc::dfEdit {top O edits} {
    variable DF
    set dst $DF($top,$O,t)
    $dst edit separator
    $dst configure -autoseparators 0
    foreach e [lsort -integer -decreasing -index 0 $edits] {
        lassign $e s n txt
        if {$n} {$dst delete $s.0 [expr {$s + $n}].0}
        if {$txt ne ""} {$dst insert $s.0 $txt}
    }
    $dst configure -autoseparators 1
    $dst edit separator
    if {[llength $edits]} {$dst mark set insert $s.0}
    # o diff sai já: sem isto, o <<Modified>> o adiaria
    $dst edit modified 0
    dfSched $top 0
}

# Posição logo depois do trecho deixado pela edição e.
proc qc::dfAfter {e} {
    lassign $e s n txt
    return [expr {$s + [regexp -all \n $txt] + 0.5}]
}

proc qc::dfBusy {top} {
    if {!$::qc::DF($top,stale)} {return 0}
    set ::qc::status "Comparando… tente de novo"
    return 1
}

# Edição que leva o trecho k do par P, do lado X, para o outro.
proc qc::dfHunkEdit {top P k X} {
    variable DF
    set h [lindex $DF($top,hunks,$P) $k]
    lassign [dfRange $P $h $X] s1 n1
    lassign [dfRange $P $h [string trim $P $X]] s2 n2
    return [list $s2 $n2 \
        [expr {$n1 ? [$DF($top,$X,t) get $s1.0 [expr {$s1 + $n1}].0] : ""}]]
}

# Leva o trecho k do par P do lado X para o outro (desfazível com Ctrl+Z lá).
proc qc::dfAccept {top P k X} {
    variable DF
    set O [string trim $P $X]
    if {!$DF($top,$O,edit) || [dfBusy $top]} {return}
    set e [dfHunkEdit $top $P $k $X]
    set DF($top,follow) [list $O [dfAfter $e] 0]
    dfEdit $top $O [list $e]
}

# Leva a diferença atual do lado X (L ou R) para o outro, ou para o
# resultado, e passa à seguinte.
proc qc::dfSend {top X} {
    variable DF
    set P [expr {$X eq "L" ? [lindex $DF($top,pairs) 0] : [lindex $DF($top,pairs) end]}]
    set O [string trim $P $X]
    if {!$DF($top,$O,edit)} {
        set ::qc::status "O lado [expr {$O eq "L" ? "esquerdo" : "direito"}] é somente leitura"
        return
    }
    set k $DF($top,cur)
    if {$k < 0 || $k >= [llength $DF($top,nav)] || [dfBusy $top]} {return}
    set confs [dfConfs $top]
    set edits {}
    foreach it [lindex $DF($top,nav) $k 2] {
        lassign $it Q j
        set i [dfInConf $confs $Q [lindex $DF($top,hunks,$Q) $j]]
        if {$i >= 0} {
            set act [dict get [lindex $confs $i] act$X]
            if {$act ne ""} {dict set edits c$i [dfConfEdit $top $i $X $act]}
        } elseif {$Q eq $P} {
            dict set edits $j [dfHunkEdit $top $P $j $X]
        }
    }
    set edits [dict values $edits]
    if {![llength $edits]} {
        set ::qc::status "Este trecho já está igual ao desse lado"
        dfGo $top 1
        return
    }
    # as linhas depois da última edição já contam o que as outras mudaram
    set line 0
    set d 0
    foreach e [lsort -integer -index 0 $edits] {
        set line [expr {[dfAfter $e] + $d}]
        incr d [expr {[regexp -all \n [lindex $e 2]] - [lindex $e 1]}]
    }
    set DF($top,follow) [list $O $line 1]
    dfEdit $top $O $edits
}

proc qc::dfAcceptAll {top X} {
    variable DF
    set P [expr {$X eq "L" ? [lindex $DF($top,pairs) 0] : [lindex $DF($top,pairs) end]}]
    set O [string trim $P $X]
    if {!$DF($top,$O,edit)} {return}
    if {![llength $DF($top,conf)]} {
        set n [expr {[lindex [split [$DF($top,$O,t) index end-1c] .] 0] - 1}]
        dfEdit $top $O [list [list 1 $n [$DF($top,$X,t) get 1.0 end-1c]]]
        return
    }
    # trecho a trecho, para não perder o lugar dos conflitos
    if {[dfBusy $top]} {return}
    set confs [dfConfs $top]
    set edits {}
    for {set i 0} {$i < [llength $confs]} {incr i} {
        if {[dict get [lindex $confs $i] act$X] ne "" || [dict get [lindex $confs $i] actL] eq
            [dict get [lindex $confs $i] actR]} {lappend edits [dfConfEdit $top $i $X set]}
    }
    set k 0
    foreach h $DF($top,hunks,$P) {
        if {[dfInConf $confs $P $h] < 0} {lappend edits [dfHunkEdit $top $P $k $X]}
        incr k
    }
    dfEdit $top $O $edits
}

# Aplica (se o usuário quiser) as alterações pendentes; 0 = cancelado.
proc qc::dfAskApply {top} {
    if {![dfDirty $top]} {return 1}
    set r [tk_messageBox -parent $top -icon question -type yesnocancel -title "Comparação" \
        -message "Aplicar as alterações antes de fechar?"]
    if {$r eq "cancel"} {return 0}
    if {$r eq "yes"} {
        dfApply $top
        if {[winfo exists $top] && [dfDirty $top]} {return 0}
    }
    return 1
}

# Grava os lados alterados na aba (como uma edição desfazível), no arquivo ou
# no index do git.
proc qc::dfApply {top} {
    variable DF
    set done {}
    foreach X $DF($top,sides) {
        if {!$DF($top,$X,edit)} {continue}
        set data [$DF($top,$X,t) get 1.0 end-1c]
        if {$data eq $DF($top,$X,orig)} {continue}
        set out [expr {$X eq "M" ? [dfResult $top] : $data}]
        if {!$DF($top,$X,nl) && [string index $out end] eq "\n"} {
            set out [string range $out 0 end-1]
        }
        set tab $DF($top,$X,tab)
        if {$tab ne ""} {set tab [edResolve $tab]}
        if {$tab ne "" && [winfo exists $tab]} {
            if {[$tab get 1.0 end-1c] ne $DF($top,$X,base)} {
                set r [tk_messageBox -parent $top -icon warning -type yesno \
                    -title "Aplicar" -message "A aba foi alterada depois de abrir a comparação." \
                    -detail "Substituir o conteúdo dela pelo da comparação?"]
                if {$r ne "yes"} {continue}
            }
            edReplace $tab $out
            lappend done "aplicado na aba (falta salvar o arquivo)"
        } elseif {$DF($top,$X,file) ne ""} {
            if {[catch {writeFile $DF($top,$X,file) $out} err]} {
                tk_messageBox -parent $top -icon error -title "Aplicar" -message $err
                continue
            }
            lappend done "gravado no arquivo"
        } elseif {[llength $DF($top,$X,index)]} {
            lassign $DF($top,$X,index) root path
            # igual ao outro lado: com o \n no fim, como o editor grava
            set O [expr {$X eq "L" ? "R" : "L"}]
            if {$data eq [$DF($top,$O,t) get 1.0 end-1c]} {set out $data}
            if {[catch {
                if {[lindex [gitIndexEntry $root $path] 1] ne $DF($top,$X,isha)} {
                    set r [tk_messageBox -parent $top -icon warning -type yesno \
                        -title "Aplicar" -message "O index já tem outra versão deste arquivo." \
                        -detail "Substituir o que está preparado para o commit pelo lado da comparação?"]
                    if {$r ne "yes"} {continue}
                }
                set DF($top,$X,isha) [gitStage $root $path $out]
            } err opts]} {
                if {[dict get $opts -code] == 4} {continue}
                tk_messageBox -parent $top -icon error -title "Aplicar" -message $err
                continue
            }
            lappend done "preparado no index para o commit"
        } else {
            continue
        }
        set DF($top,$X,base) $out
        set DF($top,$X,orig) $data
    }
    dfStatus $top
    if {![llength $done]} {return}
    set ::qc::status "Alterações: [join $done {; }]"
    if {[llength $DF($top,merge)]} {
        set n [dfPending $top]
        if {$n} {
            append ::qc::status "; $n conflito(s) pendente(s) continuam com os marcadores"
        } else {
            mergeDone $top
        }
    } elseif {[dfPending $top]} {
        append ::qc::status "; [dfPending $top] sem escolha: ficou o texto atual"
    }
}

proc qc::dfClose {top} {
    if {[dfAskApply $top]} {destroy $top}
}

# Conflitos resolvidos e aplicados na aba: salvar e avisar o git.
proc qc::mergeDone {top} {
    variable DF
    lassign $DF($top,merge) root rel
    set w [edResolve $DF($top,M,tab)]
    if {$w eq "" || ![winfo exists $w]} {return}
    if {[gitIndexEntry $root $rel] ne "conflito"} {return} ;# só na aba
    set r [tk_messageBox -parent $top -icon question -type yesno -title "Conflitos" \
        -message "Não há conflitos pendentes." \
        -detail "Salvar $rel e marcá-lo como resolvido (git add)?"]
    if {$r ne "yes" || ![saveTo $::qc::TB($w,file) $w]} {return}
    if {[catch {exec -ignorestderr $::qc::gitExe -C $root --literal-pathspecs add -- $rel} err]} {
        tk_messageBox -parent $top -icon error -title "Conflitos" -message $err
        return
    }
    set ::qc::status "Resolvido: $rel"
    destroy $top
}

# --- busca (Ctrl+F) em todos os quadros ou em um só ------------------------------

proc qc::dfSideName {X} {return [dict get {L Esquerda M Resultado R Direita} $X]}

proc qc::dfFindBar {top} {
    set b [ttk::frame $top.find -padding {6 0 6 4}]
    set v ::qc::DF($top
    ttk::label $b.l -text "Localizar:"
    ttk::entry $b.pat -textvariable $v,fpat) -width 28
    ttk::button $b.prev -text "▲" -width 3 -takefocus 0 -command [list qc::dfFindNext $top 0]
    ttk::button $b.next -text "▼" -width 3 -takefocus 0 -command [list qc::dfFindNext $top 1]
    ttk::checkbutton $b.case -text "Aa" -takefocus 0 -variable $v,fcase) \
        -command [list qc::dfFindMark $top 1]
    ttk::checkbutton $b.re -text ".*" -takefocus 0 -variable $v,fre) \
        -command [list qc::dfFindMark $top 1]
    ttk::label $b.l2 -text "Em:"
    ttk::combobox $b.side -state readonly -width 9 -takefocus 0 -textvariable $v,fside) \
        -values [concat Todos [lmap X $::qc::DF($top,sides) {dfSideName $X}]]
    bind $b.side <<ComboboxSelected>> "[list qc::dfFindMark $top 1]; [list focus $b.pat]"
    ttk::label $b.info -textvariable $v,finfo) -foreground #8a8a8a
    ttk::button $b.x -text "✕" -width 3 -style Tool.TButton -takefocus 0 \
        -command [list qc::dfFindHide $top]
    pack $b.l $b.pat $b.prev $b.next $b.case $b.re -side left -padx 2
    pack $b.l2 -side left -padx {12 2}
    pack $b.side -side left -padx 2
    pack $b.info -side left -padx 8
    pack $b.x -side right
    trace add variable $v,fpat) write [list apply {{top args} {
        after cancel $::qc::DF($top,fafter)
        # tclint-disable-next-line command-args
        set ::qc::DF($top,fafter) [after 120 [list qc::dfFindMark $top 1]]
    }} $top]
    bind $b.pat <Return> "[list qc::dfFindNext $top 1]; break"
    bind $b.pat <Shift-Return> "[list qc::dfFindNext $top 0]; break"
    bind $b.pat <Control-f> "[list $b.pat selection range 0 end]; break"
}

proc qc::dfFindShow {top} {
    variable DF
    set e $top.find.pat
    if {!$DF($top,fon)} {pack $top.find -after $top.bar -side top -fill x}
    set DF($top,fon) 1
    # a seleção do lado com o foco (ou, sem ele, de qualquer um)
    set all [lmap X $DF($top,sides) {set DF($top,$X,t)}]
    foreach t [concat [list [focus -displayof $top]] $all] {
        if {$t ni $all || ![llength [$t tag ranges sel]]} {continue}
        set s [$t get sel.first sel.last]
        if {[string first \n $s] < 0} {set DF($top,fpat) $s}
        break
    }
    focus $e
    $e selection range 0 end
    $e icursor end
    dfFindMark $top 1
}

# Fecha a barra; a ocorrência atual fica selecionada no lado dela.
proc qc::dfFindHide {top} {
    variable DF
    set DF($top,fon) 0
    after cancel $DF($top,fafter)
    pack forget $top.find
    set to $DF($top,$DF($top,drv),t)
    foreach X $DF($top,sides) {
        set t $DF($top,$X,t)
        set r [$t tag ranges fcur]
        if {[llength $r]} {
            $t tag remove sel 1.0 end
            $t tag add sel {*}$r
            $t mark set insert [lindex $r 0]
            set to $t
        }
        $t tag remove found 1.0 end
        $t tag remove fcur 1.0 end
    }
    focus $to
}

# Chave de ordenação de uma posição: linhas correspondentes dos quadros
# ficam juntas (a da esquerda antes).
proc qc::dfFindKey {top X idx} {
    variable DF
    lassign [split $idx .] l c
    set m [dfMap $top $X $DF($top,main) $l]
    format %013.4f.%s.%09d.%09d $m [lsearch $DF($top,sides) $X] $l $c
}

# Refaz as ocorrências; jump = vai para a primeira a partir da vista.
proc qc::dfFindMark {top {jump 0}} {
    variable DF
    if {![winfo exists $top] || !$DF($top,fon)} {return}
    set pat $DF($top,fpat)
    set e $top.find.pat
    $e configure -style TEntry
    set DF($top,finfo) ""
    set DF($top,fhits) {}
    set o {}
    if {!$DF($top,fcase)} {lappend o -nocase}
    if {$DF($top,fre)} {lappend o -regexp}
    set hits {}
    set per {}
    foreach X $DF($top,sides) {
        set name [dfSideName $X]
        set t $DF($top,$X,t)
        $t tag remove found 1.0 end
        if {$pat eq "" || $DF($top,fside) ni [list Todos $name]} {
            $t tag remove fcur 1.0 end
            continue
        }
        set cnt {}
        if {[catch {$t search {*}$o -all -count cnt -- $pat 1.0 end} found]} {
            foreach s $DF($top,sides) {$DF($top,$s,t) tag remove fcur 1.0 end}
            set DF($top,finfo) "regex inválida"
            $e configure -style NotFound.TEntry
            return
        }
        set r {}
        foreach h $found n $cnt {
            if {$n == 0} {continue}
            set end [$t index "$h +${n}c"]
            lappend r $h $end
            lappend hits [list [dfFindKey $top $X $h] $X $h $end]
        }
        if {[llength $r]} {$t tag add found {*}$r}
        lappend per "[string tolower $name] [expr {[llength $r] / 2}]"
    }
    if {$pat eq ""} {return}
    set DF($top,fhits) [lsort -index 0 $hits]
    if {![llength $hits]} {
        foreach X $DF($top,sides) {$DF($top,$X,t) tag remove fcur 1.0 end}
        set DF($top,finfo) "nenhuma"
        $e configure -style NotFound.TEntry
        return
    }
    set DF($top,finfo) "[llength $hits] ocorrência(s): [join $per {, }]"
    if {$jump} {
        foreach X $DF($top,sides) {$DF($top,$X,t) tag remove fcur 1.0 end}
        dfFindGo $top 1
    }
}

proc qc::dfFindNext {top fwd} {
    variable DF
    if {!$DF($top,fon) || $DF($top,fpat) eq ""} {dfFindShow $top; return}
    # o texto pode ter mudado (ou a digitação ainda não foi processada)
    after cancel $DF($top,fafter)
    dfFindMark $top
    dfFindGo $top $fwd
}

# Vai para a ocorrência seguinte/anterior à atual (ou ao começo da vista).
proc qc::dfFindGo {top fwd} {
    variable DF
    set hits $DF($top,fhits)
    set n [llength $hits]
    if {!$n} {return}
    set key ""
    foreach X $DF($top,sides) {
        set r [$DF($top,$X,t) tag ranges fcur]
        if {[llength $r]} {set key [dfFindKey $top $X [lindex $r 0]]}
    }
    if {$key eq ""} {
        set X $DF($top,drv)
        set l [lindex [dfVisible $DF($top,$X,t)] 0]
        set l [expr {int([dfMap $top $X $DF($top,main) $l])}]
        # .! vem antes de qualquer ocorrência da linha
        set key [format %013.4f.! $l]
    }
    if {$fwd} {
        set k 0
        while {$k < $n && [string compare [lindex $hits $k 0] $key] <= 0} {incr k}
        if {$k == $n} {set k 0}
    } else {
        set k [expr {$n - 1}]
        while {$k >= 0 && [string compare [lindex $hits $k 0] $key] >= 0} {incr k -1}
        if {$k < 0} {set k [expr {$n - 1}]}
    }
    foreach X $DF($top,sides) {$DF($top,$X,t) tag remove fcur 1.0 end}
    lassign [lindex $hits $k] - X from to
    set t $DF($top,$X,t)
    $t tag add fcur $from $to
    # este lado passa a comandar a rolagem; o outro o acompanha
    set DF($top,drv) $X
    $t see $to
    $t see $from
    dfSync $top $X
    set DF($top,finfo) "[expr {$k + 1}] de $n ([string tolower [dfSideName $X]])"
}

# Troca o texto do editor w por new, mexendo só nas linhas que mudaram (o
# resto fica intacto: cursor, dobras, destaque); desfazível de uma vez.
proc qc::edReplace {w new} {
    set old [$w get 1.0 end-1c]
    if {$old eq $new} {return}
    set ol [split $old \n]
    set nl [split $new \n]
    set m [expr {min([llength $ol], [llength $nl])}]
    set p 0
    while {$p < $m && [lindex $ol $p] eq [lindex $nl $p]} {incr p}
    set q 0
    while {$q < $m - $p && [lindex $ol end-$q] eq [lindex $nl end-$q]} {incr q}
    set lo [string length $old]
    set ln [string length $new]
    set pc [string length [join [lrange $ol 0 [expr {$p - 1}]] \n]]
    if {$p > 0} {incr pc}
    set sc [string length [join [lrange $ol end-[expr {$q - 1}] end] \n]]
    if {$q > 0} {incr sc}
    if {$q == 0} {set sc 0}
    set pc [expr {min($pc, $lo, $ln)}]
    set sc [expr {min($sc, $lo - $pc, $ln - $pc)}]
    if {[string range $old 0 $pc-1] ne [string range $new 0 $pc-1]
        || [string range $old $lo-$sc end] ne [string range $new $ln-$sc end]} {
        set pc 0
        set sc 0
    }
    set mid [string range $new $pc [expr {$ln - $sc - 1}]]
    $w edit separator
    $w configure -autoseparators 0
    set i1 [$w index "1.0 + $pc chars"]
    set i2 [$w index "end-1c - $sc chars"]
    if {[$w compare $i1 < $i2]} {$w delete $i1 $i2}
    if {$mid ne ""} {$w insert $i1 $mid}
    $w configure -autoseparators 1
    $w edit separator
    gitSched $w 0
}

# --- pontos de entrada ------------------------------------------------------

# Aba w (padrão: a ativa) × versão no HEAD; line: vai ao trecho dessa linha.
proc qc::diffHead {{w ""} {line 0}} {
    variable TB
    if {$w eq ""} {set w $::qc::ed}
    gitPopHide
    set f $TB($w,file)
    if {$f eq ""} {
        set ::qc::status "Salve o arquivo para compará-lo com o git"
        return
    }
    set repo [gitRepo [file dirname $f]]
    if {![llength $repo]} {
        set ::qc::status "O arquivo não está num repositório git"
        return
    }
    lassign $repo root prefix
    set rel $prefix[file tail $f]
    lassign [gitShow $root HEAD $rel] ok data
    set tail [file tail $f]
    if {!$ok} {
        set data ""
        set lt "$tail — não existe no HEAD"
    } else {
        set lt "$tail — HEAD"
    }
    if {[mergeFirst $w [$w get 1.0 end-1c] $data]} {return}
    if {[catch {exec $::qc::gitExe -C $root rev-parse --verify --quiet HEAD:$rel} sha]} {set sha ""}
    set top [diffOpen [dfSpec $lt $data edit 1 index [list $root $rel] isha $sha path $f] \
        [dfSpec "$tail — atual" [$w get 1.0 end-1c] edit 1 tab $w path $f] "$tail: HEAD × atual"]
    if {$top ne "" && $line > 0} {set ::qc::DF($top,goto) [list R $line]}
    return $top
}

# Aba ativa × outro arquivo escolhido.
proc qc::diffWithFile {} {
    variable TB
    set w $::qc::ed
    set f $TB($w,file)
    set p [chooseFile "Comparar com…" [expr {$f ne "" ? [file dirname $f] : [pwd]}]]
    if {$p eq ""} {return}
    set p [file normalize $p]
    set o [tabForFile $p]
    if {$o ne ""} {
        set L [dfSpec [file tail $p] [$o get 1.0 end-1c] edit 1 tab $o path $p]
    } elseif {[catch {readFile $p} data]} {
        set ::qc::status "Não foi possível ler: $data"
        return
    } else {
        set L [dfSpec [file tail $p] $data edit 1 file $p path $p]
    }
    set name [expr {$f eq "" ? "Sem título" : [file tail $f]}]
    if {$f ne "" && [mergeFirst $w [$w get 1.0 end-1c] [dict get $L text]]} {return}
    diffOpen $L [dfSpec $name [$w get 1.0 end-1c] edit 1 tab $w path $f] \
        "[file tail $p] × $name"
}

# ---------------------------------------------------------------------------
# Histórico do git
# ---------------------------------------------------------------------------
# Janela .ghN com os commits do arquivo ativo (seguindo renomeações) ou do
# repositório todo; embaixo, os arquivos e a mensagem do commit selecionado.
# Tudo é lido do git em segundo plano.
#   GH(<top>,root)    raiz do repositório
#   GH(<top>,path)    arquivo acompanhado, relativo à raiz ("" = repositório)
#   GH(<top>,log)     canal do git log ("" quando terminou)
#   GH(<top>,buf)     saída do log ainda não processada
#   GH(<top>,rows)    {hash curto data autor assunto} de cada commit, em ordem
#   GH(<top>,p,<H>)   {caminho anterior} do arquivo acompanhado no commit H
#   GH(<top>,show)    canal do git show do commit selecionado
#   GH(<top>,f,<id>)  {situação caminho anterior} de um arquivo do commit

namespace eval qc {
    variable GH
    array set GH {}
}

proc qc::gitHistory {{whole 0}} {
    variable GH
    variable C
    variable cfg
    if {$::qc::gitExe eq ""} {
        set ::qc::status "git não encontrado"
        return
    }
    set f $::qc::TB($::qc::ed,file)
    if {!$whole && $f eq ""} {
        set ::qc::status "Salve o arquivo para ver o histórico dele"
        return
    }
    if {$f ne ""} {
        set dir [file dirname $f]
    } elseif {$cfg(folder) ne ""} {
        set dir $cfg(folder)
    } else {
        set dir [pwd]
    }
    set repo [gitRepo $dir]
    if {![llength $repo]} {
        set ::qc::status "Não é um repositório git: $dir"
        return
    }
    lassign $repo root prefix
    set rel [expr {$whole ? "" : "$prefix[file tail $f]"}]

    set top .gh[incr ::qc::tabSeq]
    toplevel $top -background $C(ui)
    wm withdraw $top
    set what [expr {$rel eq "" ? [file tail $root] : $rel}]
    wm title $top "Histórico — $what  —  qconsole"
    wm geometry $top 1100x720+[expr {[winfo rootx .] + 60}]+[expr {[winfo rooty .] + 40}]
    wm minsize $top 500 300
    array set GH [list $top,root $root $top,path $rel $top,log "" $top,buf "" \
        $top,rows {} $top,show "" $top,filter "" $top,fafter "" $top,last $rel \
        $top,cur ""]

    set b [ttk::frame $top.bar -padding {6 4}]
    ttk::label $b.l -text [expr {$rel eq "" ? "Repositório $root" : "Arquivo $rel"}]
    ttk::label $b.n -text "Lendo…"
    ttk::entry $b.e -width 28 -textvariable ::qc::GH($top,filter)
    ttk::label $b.fl -text "Filtrar:"
    pack $b.l -side left
    pack $b.e $b.fl $b.n -side right -padx {6 0}
    pack $b -side top -fill x
    bind $b.e <KeyRelease> [list qc::ghFilterSched $top]

    ttk::panedwindow $top.pw -orient vertical
    set lf [ttk::frame $top.lf]
    set tv [ttk::treeview $lf.tv -columns {hash date author subject} -show headings \
        -selectmode browse -yscrollcommand [list $lf.sy set]]
    ttk::scrollbar $lf.sy -orient vertical -command [list $tv yview]
    foreach {col lb w st} {hash Commit 80 0 date Data 130 0 author Autor 160 0 subject Mensagem 500 1} {
        $tv heading $col -text $lb -anchor w
        $tv column $col -width $w -stretch $st -anchor w
    }
    grid $tv $lf.sy -sticky nsew
    grid columnconfigure $lf 0 -weight 1
    grid rowconfigure $lf 0 -weight 1

    ttk::panedwindow $top.bp -orient horizontal
    set ff [ttk::frame $top.ff]
    set fv [ttk::treeview $ff.tv -columns {st path} -show headings -selectmode browse \
        -yscrollcommand [list $ff.sy set]]
    ttk::scrollbar $ff.sy -orient vertical -command [list $fv yview]
    $fv heading st -text "" -anchor w
    $fv heading path -text "Arquivos do commit" -anchor w
    $fv column st -width 34 -stretch 0 -anchor center
    $fv column path -width 360 -stretch 1 -anchor w
    set bb [ttk::frame $top.act -padding {6 4}]
    ttk::button $bb.prev -text "Comparar com o anterior" -command [list qc::ghDiff $top prev]
    ttk::button $bb.cur -text "Comparar com o atual" -command [list qc::ghDiff $top cur]
    ttk::button $bb.open -text "Abrir esta versão" -command [list qc::ghDiff $top open]
    ttk::button $bb.copy -text "Copiar hash" -command [list qc::ghCopy $top]
    pack $bb.prev $bb.cur $bb.open $bb.copy -side left -padx {0 4}
    grid $fv $ff.sy -sticky nsew
    grid columnconfigure $ff 0 -weight 1
    grid rowconfigure $ff 0 -weight 1

    set df [ttk::frame $top.df]
    set dt [text $df.t -background $C(edbg) -foreground $C(edfg) -font QcMono -wrap word \
        -bd 0 -highlightthickness 0 -padx 8 -pady 6 -cursor arrow -insertwidth 0 \
        -selectbackground $C(sel) -selectforeground {} -inactiveselectbackground $C(sel) \
        -yscrollcommand [list $df.sy set] -state disabled]
    ttk::scrollbar $df.sy -orient vertical -command [list $dt yview]
    $dt tag configure muted -foreground $C(gutfg)
    grid $dt $df.sy -sticky nsew
    grid columnconfigure $df 0 -weight 1
    grid rowconfigure $df 0 -weight 1

    $top.bp add $ff -weight 1
    $top.bp add $df -weight 1
    $top.pw add $lf -weight 3
    $top.pw add $top.bp -weight 2
    pack $top.act -side bottom -fill x
    pack $top.pw -side top -fill both -expand 1

    bind $tv <<TreeviewSelect>> [list qc::ghSelect $top]
    bind $tv <Double-1> [list qc::ghDiff $top prev]
    bind $tv <Return> [list qc::ghDiff $top prev]
    bind $fv <Double-1> [list qc::ghDiff $top prev]
    bind $fv <Return> [list qc::ghDiff $top prev]
    bind $top <Escape> [list destroy $top]
    bind $top <Destroy> [list apply {{top w} {
        if {$w ne $top} {return}
        foreach k {log show} {
            if {$::qc::GH($top,$k) ne ""} {catch {close $::qc::GH($top,$k)}}
        }
        after cancel $::qc::GH($top,fafter)
        array unset ::qc::GH $top,*
    }} $top %W]

    set cmd [list $::qc::gitExe -C $root log --no-color "--date=format:%Y-%m-%d %H:%M" \
        --format=%x1e%H%x1f%h%x1f%ad%x1f%an%x1f%s --max-count=5000]
    if {$rel ne ""} {lappend cmd --follow -M --name-status -- $rel}
    if {[catch {open |[list {*}$cmd 2>@1] r} ch]} {
        $b.n configure -text "Erro: $ch"
        return
    }
    fconfigure $ch -blocking 0
    setEncoding $ch
    set GH($top,log) $ch
    chan event $ch readable [list qc::ghRead $top $ch]
    wm deiconify $top
    raise $top
    focus $tv
    return $top
}

proc qc::ghRead {top ch} {
    variable GH
    if {![info exists GH($top,log)]} {catch {close $ch}; return}
    append GH($top,buf) [read $ch]
    set eof [eof $ch]
    set recs [split $GH($top,buf) \x1e]
    if {$eof} {
        set GH($top,buf) ""
    } else {
        # o último registro pode estar pela metade
        set GH($top,buf) [lindex $recs end]
        set recs [lrange $recs 0 end-1]
    }
    set tv $top.lf.tv
    set first [expr {![llength $GH($top,rows)]}]
    foreach rec $recs {
        set ls [split [string trim $rec \n] \n]
        set head [split [lindex $ls 0] \x1f]
        if {[llength $head] < 5} {continue}
        lassign $head H h date author subj
        if {$GH($top,path) ne ""} {
            set p $GH($top,last)
            set old $p
            foreach l [lrange $ls 1 end] {
                set fs [split $l \t]
                if {[llength $fs] < 2} {continue}
                set p [lindex $fs end]
                set old [expr {[llength $fs] > 2 ? [lindex $fs 1] : $p}]
                break
            }
            # commits mais antigos: o arquivo ainda tinha o nome anterior
            set GH($top,last) $old
            set GH($top,p,$H) [list $p $old]
        }
        set row [list $H $h $date $author $subj]
        lappend GH($top,rows) $row
        if {[ghMatch $top $row]} {
            $tv insert {} end -id $H -values [list $h $date $author $subj]
        }
    }
    if {$first && [llength [$tv children {}]]} {
        set i [lindex [$tv children {}] 0]
        $tv selection set $i
        $tv focus $i
    }
    set n [llength $GH($top,rows)]
    $top.bar.n configure -text "$n commit[expr {$n == 1 ? "" : "s"}][expr {$eof ? "" : "…"}]"
    if {$eof} {
        catch {close $ch}
        set GH($top,log) ""
        if {!$n} {$top.bar.n configure -text "Nenhum commit"}
    }
}

proc qc::ghMatch {top row} {
    set pat $::qc::GH($top,filter)
    if {$pat eq ""} {return 1}
    lassign $row H h date author subj
    return [expr {[string first [string tolower $pat] [string tolower "$H $author $subj"]] >= 0}]
}

proc qc::ghFilterSched {top} {
    variable GH
    after cancel $GH($top,fafter)
    # tclint-disable-next-line command-args
    set GH($top,fafter) [after 200 [list qc::ghFilter $top]]
}

proc qc::ghFilter {top} {
    variable GH
    if {![info exists GH($top,rows)]} {return}
    set tv $top.lf.tv
    set sel [$tv selection]
    $tv delete [$tv children {}]
    foreach row $GH($top,rows) {
        if {[ghMatch $top $row]} {
            lassign $row H h date author subj
            $tv insert {} end -id $H -values [list $h $date $author $subj]
        }
    }
    if {$sel ne "" && [$tv exists $sel]} {
        $tv selection set $sel
        $tv see $sel
    }
}

proc qc::ghCommit {top} {
    lindex [$top.lf.tv selection] 0
}

# Commit selecionado: mensagem e arquivos (git show em segundo plano).
proc qc::ghSelect {top} {
    variable GH
    set H [ghCommit $top]
    if {$H eq "" || $H eq $GH($top,cur)} {return}
    set GH($top,cur) $H
    if {$GH($top,show) ne ""} {catch {close $GH($top,show)}}
    set cmd [list $::qc::gitExe -C $GH($top,root) show --no-color "--date=format:%Y-%m-%d %H:%M" \
        "--format=%H%x1f%an <%ae>%x1f%ad%x1f%B%x1e" --name-status -M \
        --diff-merges=first-parent $H]
    if {[catch {open |[list {*}$cmd 2>@1] r} ch]} {return}
    fconfigure $ch -blocking 0
    setEncoding $ch
    set GH($top,show) $ch
    set GH($top,sbuf) ""
    chan event $ch readable [list qc::ghShowRead $top $ch $H]
}

proc qc::ghShowRead {top ch H} {
    variable GH
    if {![info exists GH($top,show)] || $GH($top,show) ne $ch} {catch {close $ch}; return}
    append GH($top,sbuf) [read $ch]
    if {![eof $ch]} {return}
    catch {close $ch}
    set GH($top,show) ""
    set out $GH($top,sbuf)
    set i [string first \x1e $out]
    if {$i < 0} {return}
    lassign [split [string range $out 0 [expr {$i - 1}]] \x1f] full author date msg
    set dt $top.df.t
    $dt configure -state normal
    $dt delete 1.0 end
    $dt insert end "$full\n" muted "$author  ·  $date\n\n" muted [string trim $msg]
    $dt configure -state disabled
    set fv $top.ff.tv
    $fv delete [$fv children {}]
    array unset GH $top,f,*
    set followed [expr {[info exists GH($top,p,$H)] ? [lindex $GH($top,p,$H) 0] : ""}]
    set k 0
    set pick ""
    foreach l [split [string range $out [expr {$i + 1}] end] \n] {
        set fs [split $l \t]
        if {[llength $fs] < 2} {continue}
        set st [string index [lindex $fs 0] 0]
        set p [lindex $fs end]
        set old [expr {[llength $fs] > 2 ? [lindex $fs 1] : $p}]
        set shown [expr {$old ne $p ? "$old → $p" : $p}]
        set id f[incr k]
        $fv insert {} end -id $id -values [list $st $shown]
        set GH($top,f,$id) [list $st $p $old]
        if {$p eq $followed || ($pick eq "" && $k == 1)} {set pick $id}
    }
    if {$pick ne ""} {
        $fv selection set $pick
        $fv see $pick
    }
}

# Arquivo escolhido: {situação caminho anterior} ("" se nenhum).
proc qc::ghFile {top} {
    variable GH
    set id [lindex [$top.ff.tv selection] 0]
    if {$id ne "" && [info exists GH($top,f,$id)]} {return $GH($top,f,$id)}
    set H [ghCommit $top]
    if {$H ne "" && [info exists GH($top,p,$H)]} {
        lassign $GH($top,p,$H) p old
        return [list M $p $old]
    }
    return ""
}

proc qc::ghCopy {top} {
    set H [ghCommit $top]
    if {$H eq ""} {return}
    clipboard clear
    clipboard append $H
    set ::qc::status "Hash copiado: $H"
}

# mode: prev (commit × anterior), cur (commit × arquivo atual) ou open
# (abre a versão do commit numa aba).
proc qc::ghDiff {top mode} {
    variable GH
    set H [ghCommit $top]
    set fi [ghFile $top]
    if {$H eq "" || $fi eq ""} {return}
    lassign $fi st p old
    set root $GH($top,root)
    set h [string range $H 0 6]
    set tail [file tail $p]
    lassign [gitShow $root $H $p] okR dataR
    if {!$okR} {set dataR ""}
    switch -- $mode {
        prev {
            set dataL ""
            if {$st ne "A"} {
                lassign [gitShow $root $H^ $old] okL dataL
                if {!$okL} {set dataL ""}
            }
            set L [dfSpec "[file tail $old] @ $h^" $dataL path $p]
            set R [dfSpec "$tail @ $h" $dataR path $p]
            diffOpen $L $R "$tail: $h^ × $h"
        }
        cur {
            # o arquivo acompanhado tem hoje o nome atual
            set now [expr {$GH($top,path) ne "" ? $GH($top,path) : $p}]
            set abs [file normalize [file join $root $now]]
            set w [tabForFile $abs]
            if {$w ne ""} {
                if {[mergeFirst $w [$w get 1.0 end-1c] $dataR]} {return}
                set R [dfSpec "[file tail $abs] — atual" [$w get 1.0 end-1c] edit 1 tab $w path $abs]
            } elseif {[file isfile $abs] && ![catch {readFile $abs} data]} {
                if {[llength [dfMarkers $data]] && ![llength [dfMarkers $dataR]]} {
                    return [mergeOpen $root $now]
                }
                set R [dfSpec "[file tail $abs] — atual" $data edit 1 file $abs path $abs]
            } else {
                set R [dfSpec "[file tail $abs] — não existe mais" "" path $abs]
            }
            diffOpen [dfSpec "$tail @ $h" $dataR path $p] $R "$tail: $h × atual"
        }
        open {
            if {$st eq "D"} {
                set ::qc::status "O arquivo foi removido neste commit"
                return
            }
            set d [file join [tmpDir] versoes]
            file mkdir $d
            set tmp [file join $d "[file rootname $tail]@$h[file extension $tail]"]
            writeFile $tmp $dataR
            openFile $tmp
        }
    }
}

# ---------------------------------------------------------------------------
# Refatorar: renomear símbolo em todos os arquivos da pasta
# ---------------------------------------------------------------------------
# Shift+F6 num nome: acha as ocorrências dele (o nome inteiro, ou a última
# parte de um nome qualificado como ns::nome) nas abas abertas e nos arquivos
# da pasta, segundo a regex de palavra da linguagem de cada arquivo; mostra
# tudo numa lista com prévia, onde cada arquivo/ocorrência pode ser
# desmarcado. Arquivos de outra linguagem começam desmarcados. Abas abertas
# mudam no buffer (Ctrl+Z desfaz, nada é salvo); os demais arquivos são
# gravados no disco. Editar > Desfazer em arquivos volta tudo o que não mudou depois.
# Estado da janela em RN(<top>,...); RN(<top>,src) = lista de
# {arquivo aba linguagem texto ocorrências}, ocorrência = {linha col marcada}.

namespace eval qc {
    variable RN
    array set RN {}
    variable rnUndo {} ;# última renomeação/substituição: {rótulo {{arquivo aba antes depois} ...}}
}

# Ocorrências de name em data (lista de {linha col}, linha a partir de 1).
proc qc::rnScan {data name re} {
    set out {}
    set n [string length $name]
    set g [expr {[lindex [regexp -about -- $re] 0] + 1}]
    set qn ::$name
    set ln 0
    foreach line [split $data \n] {
        incr ln
        if {[string first $name $line] < 0} {continue}
        set all [regexp -all -inline -indices -- $re $line]
        for {set i 0} {$i < [llength $all]} {incr i $g} {
            lassign [lindex $all $i] a z
            set w [string range $line $a $z]
            if {$w eq $name} {
                lappend out [list $ln $a]
            } elseif {[string range $w end-[expr {$n + 1}] end] eq $qn} {
                lappend out [list $ln [expr {$z - $n + 1}]]
            }
        }
    }
    return $out
}

# Termina já a varredura da pasta (até ~3 s), para a lista ficar completa.
proc qc::projIndexFinish {} {
    variable PS
    if {$PS(root) eq ""} {return}
    if {$PS(done)} {return}
    projIndexRequeue
    set t0 [clock milliseconds]
    set PS(inline) 1
    try {
        while {!$PS(done) && [clock milliseconds] - $t0 < 3000} {
            after cancel $PS(after)
            projIndexStep
        }
    } finally {
        set PS(inline) 0
    }
}

# Fontes a examinar: {arquivo aba} — a aba ativa, as abas da pasta (todas,
# sem pasta aberta) e os arquivos da pasta que não estão abertos.
proc qc::rnSources {local} {
    variable PX
    variable cfg
    variable TB
    set cur $::qc::ed
    if {$local} {return [list [list $TB($cur,file) $cur]]}
    set root $cfg(folder)
    set out {}
    set seen [dict create]
    foreach w $::qc::tabs {
        set f $TB($w,file)
        if {$w ne $cur && $root ne "" && ($f eq "" || [string first $root/ $f] != 0)} {
            continue
        }
        lappend out [list $f $w]
        if {$f ne ""} {dict set seen $f 1}
    }
    if {$root ne ""} {
        projIndexFinish
        foreach f [lsort [array names PX]] {
            if {![dict exists $seen $f]} {lappend out [list $f ""]}
        }
    }
    return $out
}

proc qc::rnImages {} {
    variable C
    foreach nm {qcChkOff qcChkOn qcChkPart} {
        catch {image delete $nm}
        image create photo $nm -width 14 -height 14
        $nm put $C(gutfg) -to 1 1 13 13
        $nm put $C(edbg) -to 2 2 12 12
    }
    qcChkPart put $C(edfg) -to 4 4 10 10
    foreach {x y} {3 7 4 8 5 9 6 10 7 9 8 8 9 7 10 6 11 5 12 4} {
        qcChkOn put $C(edfg) -to $x [expr {$y - 1}] [expr {$x + 1}] [expr {$y + 1}]
    }
}

# Shift+F6: renomeia o nome no cursor.
proc qc::renameSymbol {} {
    variable ed
    variable C
    variable RN
    variable cfg
    set wd [wordAt insert 1]
    if {![llength $wd]} {
        set ::qc::status "Nenhum nome no cursor"
        return
    }
    lassign $wd full a
    foreach t [$ed tag names $a] {
        if {$t eq "keyword"} {
            set ::qc::status "$full é palavra-chave da linguagem"
            return
        }
    }
    set name [defKey $full]
    set lang [edLang $ed]

    set top .rn
    destroy $top
    array unset RN $top,*
    rnImages
    toplevel $top -background $C(ui)
    wm withdraw $top
    wm title $top "Renomear $name  —  qconsole"
    wm transient $top .
    wm geometry $top 900x600+[expr {[winfo rootx .] + 80}]+[expr {[winfo rooty .] + 60}]
    wm minsize $top 500 300
    array set RN [list $top,name $name $top,lang $lang $top,new $name \
        $top,local [expr {$cfg(folder) eq ""}] $top,src {} $top,ed $ed]

    set b [ttk::frame $top.bar -padding {8 8 8 4}]
    ttk::label $b.l -text "Renomear  $name  para:"
    ttk::entry $b.e -width 36 -textvariable ::qc::RN($top,new) -font QcMono
    ttk::checkbutton $b.loc -text "Só neste arquivo" -variable ::qc::RN($top,local) \
        -command [list qc::rnFill $top]
    pack $b.l -side left
    pack $b.e -side left -padx 6 -fill x -expand 1
    pack $b.loc -side left -padx {6 0}
    ttk::label $top.info -padding {8 0 8 4}
    pack $b $top.info -side top -fill x
    if {$cfg(folder) eq ""} {$b.loc state disabled}

    set bb [ttk::frame $top.act -padding {8 4 8 8}]
    ttk::label $bb.h -text "Espaço/clique na caixa: marcar   Duplo clique: abrir" \
        -foreground $C(gutfg)
    ttk::button $bb.ok -text "Renomear" -command [list qc::rnApply $top]
    ttk::button $bb.no -text "Cancelar" -command [list destroy $top]
    pack $bb.h -side left
    pack $bb.no $bb.ok -side right -padx {4 0}
    pack $bb -side bottom -fill x

    ttk::panedwindow $top.pw -orient vertical
    set lf [ttk::frame $top.lf]
    set tv [ttk::treeview $lf.tv -show tree -selectmode browse \
        -yscrollcommand [list $lf.sy set]]
    ttk::scrollbar $lf.sy -orient vertical -command [list $tv yview]
    grid $tv $lf.sy -sticky nsew
    grid columnconfigure $lf 0 -weight 1
    grid rowconfigure $lf 0 -weight 1
    set pf [ttk::frame $top.pf]
    set pv [text $pf.t -background $C(edbg) -foreground $C(edfg) -font QcMono -wrap none \
        -bd 0 -highlightthickness 0 -padx 8 -pady 6 -cursor arrow -insertwidth 0 \
        -height 9 -state disabled]
    $pv tag configure muted -foreground $C(gutfg)
    $pv tag configure cur -background [blend $C(edfg) $C(edbg) 0.06]
    $pv tag configure old -background [blend #c0504d $C(edbg) 0.45]
    $pv tag configure new -background [blend $C(gitadd) $C(edbg) 0.45]
    pack $pv -fill both -expand 1
    $top.pw add $lf -weight 3
    $top.pw add $pf -weight 1
    pack $top.pw -fill both -expand 1 -padx 8

    bind $tv <<TreeviewSelect>> [list qc::rnPreview $top]
    bind $tv <ButtonPress-1> [list qc::rnClick $top %x %y]
    bind $tv <Double-1> [list qc::rnOpen $top]
    bind $tv <space> [list qc::rnToggle $top {}]
    bind $tv <Return> [list qc::rnApply $top]
    bind $b.e <Return> [list qc::rnApply $top]
    bind $b.e <KeyRelease> [list qc::rnCheck $top]
    bind $top <Escape> [list destroy $top]
    bind $top <Destroy> [list if {"%W" eq "$top"} [list array unset ::qc::RN $top,*]]

    rnFill $top
    wm deiconify $top
    raise $top
    focus $b.e
    $b.e selection range 0 end
    $b.e icursor end
    return $top
}

# (Re)monta a lista de ocorrências.
proc qc::rnFill {top} {
    variable RN
    variable TB
    set tv $top.lf.tv
    $tv delete [$tv children {}]
    set name $RN($top,name)
    set src {}
    . configure -cursor watch
    $top configure -cursor watch
    update idletasks
    foreach s [rnSources $RN($top,local)] {
        lassign $s f w
        if {$w ne ""} {
            if {![winfo exists $w]} {continue}
            set data [$w get 1.0 end-1c]
            set id [edLang $w]
        } else {
            if {[catch {file size $f} sz] || $sz > 4000000} {continue}
            if {[catch {readFile $f} data]} {continue}
            if {[string first $name $data] < 0} {continue}
            set id [langForFile $f $data]
        }
        set occ [rnScan $data $name [acWordRe $id]]
        if {![llength $occ]} {continue}
        set on [expr {$id eq $RN($top,lang)}]
        # ordem: a aba ativa, os da mesma linguagem, os demais
        set key [expr {$w eq $RN($top,ed) ? 0 : $on ? 1 : 2}]
        lappend src [list $f $w $id $data [lmap o $occ {linsert $o end $on}] $key]
    }
    set src [lmap s [lsort -integer -index 5 $src] {lrange $s 0 4}]
    . configure -cursor {}
    $top configure -cursor {}
    set RN($top,src) $src
    set root $::qc::cfg(folder)
    set i 0
    set first ""
    foreach s $src {
        lassign $s f w id data occ
        if {$f eq ""} {
            set lb "Sem título"
        } elseif {$root ne "" && [string first $root/ $f] == 0} {
            set lb [string range $f [string length $root]+1 end]
        } else {
            set lb $f
        }
        if {$w ne "" && [$w edit modified]} {append lb "  •"}
        if {$id ne $RN($top,lang)} {append lb "  ([lget name $id])"}
        $tv insert {} end -id f$i -text "$lb   ([llength $occ])" -open 1
        set lines [split $data \n]
        set k 0
        foreach o $occ {
            lassign $o l c
            set txt [string trim [string map {\t "    "} [lindex $lines $l-1]]]
            if {[string length $txt] > 140} {set txt "[string range $txt 0 138]…"}
            $tv insert f$i end -id o$i.$k -text [format "%5d   %s" $l $txt]
            if {$first eq "" && ($w eq $RN($top,ed) || $w eq "")} {set first o$i.$k}
            incr k
        }
        rnMarks $top $i
        incr i
    }
    if {$first eq "" && $i} {set first o0.0}
    if {$first ne ""} {
        $tv selection set $first
        $tv focus $first
        $tv see $first
    }
    rnCheck $top
}

# Atualiza as caixas do arquivo i.
proc qc::rnMarks {top i} {
    variable RN
    set tv $top.lf.tv
    set occ [lindex $RN($top,src) $i 4]
    set n 0
    set k 0
    foreach o $occ {
        set on [lindex $o 2]
        incr n $on
        $tv item o$i.$k -image [expr {$on ? "qcChkOn" : "qcChkOff"}]
        incr k
    }
    $tv item f$i -image [expr {$n == 0 ? "qcChkOff" : $n == [llength $occ] ? "qcChkOn" : "qcChkPart"}]
}

proc qc::rnClick {top x y} {
    set tv $top.lf.tv
    set it [$tv identify item $x $y]
    if {$it eq "" || [$tv identify element $x $y] ne "image"} {return}
    rnToggle $top $it
}

# Marca/desmarca a ocorrência ou o arquivo inteiro (it = {}: o selecionado).
proc qc::rnToggle {top it} {
    variable RN
    set tv $top.lf.tv
    if {$it eq ""} {set it [$tv focus]}
    if {$it eq ""} {return}
    if {[regexp {^f(\d+)$} $it -> i]} {
        set occ [lindex $RN($top,src) $i 4]
        set v [expr {![llength [lsearch -all -index 2 $occ 1]] ? 1 : 0}]
        if {[llength [lsearch -all -index 2 $occ 1]] < [llength $occ]} {set v 1}
        set occ [lmap o $occ {lreplace $o 2 2 $v}]
        lset RN($top,src) $i 4 $occ
    } elseif {[regexp {^o(\d+)\.(\d+)$} $it -> i k]} {
        set v [lindex $RN($top,src) $i 4 $k 2]
        lset RN($top,src) $i 4 $k 2 [expr {!$v}]
    } else {
        return
    }
    rnMarks $top $i
    rnPreview $top
    rnCheck $top
}

# Prévia da ocorrência selecionada: linhas em volta, a linha antiga e a nova.
proc qc::rnPreview {top} {
    variable RN
    set tv $top.lf.tv
    set pv $top.pf.t
    set it [$tv focus]
    if {[regexp {^f(\d+)$} $it -> i]} {set it o$i.0}
    $pv configure -state normal
    $pv delete 1.0 end
    if {[regexp {^o(\d+)\.(\d+)$} $it -> i k]} {
        lassign [lindex $RN($top,src) $i] f w id data occ
        lassign [lindex $occ $k] l c on
        set n [string length $RN($top,name)]
        set new $RN($top,new)
        set lines [split $data \n]
        for {set j [expr {max(1, $l - 3)}]} {$j <= min([llength $lines], $l + 3)} {incr j} {
            set s [string map {\t "    "} [lindex $lines $j-1]]
            if {$j != $l} {
                $pv insert end [format "%5d  " $j] muted "  $s\n"
                continue
            }
            set raw [lindex $lines $j-1]
            set pre [string map {\t "    "} [string range $raw 0 $c-1]]
            set post [string map {\t "    "} [string range $raw $c+$n end]]
            $pv insert end [format "%5d  " $j] muted "- $pre" cur \
                [string range $raw $c [expr {$c + $n - 1}]] {cur old} "$post\n" cur
            if {$on} {
                $pv insert end "       " muted "+ $pre" cur $new {cur new} "$post\n" cur
            } else {
                $pv insert end "       " muted "  (desmarcada: fica como está)\n" muted
            }
        }
    }
    $pv configure -state disabled
}

# Valida o novo nome e atualiza a linha de informação.
proc qc::rnCheck {top} {
    variable RN
    if {![winfo exists $top]} {return}
    set new $RN($top,new)
    set nOcc 0
    set nFile 0
    foreach s $RN($top,src) {
        set m [llength [lsearch -all -index 2 [lindex $s 4] 1]]
        incr nOcc $m
        if {$m} {incr nFile}
    }
    set re [acWordRe $RN($top,lang)]
    set ok 0
    set fg ""
    if {![llength $RN($top,src)]} {
        set msg "Nenhuma ocorrência encontrada"
    } elseif {$new eq $RN($top,name)} {
        set msg "$nOcc ocorrência(s) marcada(s) em $nFile arquivo(s) — digite o novo nome"
    } elseif {![regexp "^(?:$re)\$" $new] || [string match *::* $new]} {
        set msg "\"$new\" não é um nome válido nesta linguagem"
        set fg #c0504d
    } else {
        set ok [expr {$nOcc > 0}]
        set msg "$nOcc ocorrência(s) em $nFile arquivo(s)"
        set defs [findDefs $new]
        if {[llength $defs]} {
            set d [lindex $defs 0]
            set where [file tail [lindex $d 0]]
            append msg "   —   atenção: \"$new\" já existe ($where:[lindex $d 3])"
            set fg #d08a2c
        }
    }
    $top.info configure -text $msg -foreground $fg
    $top.act.ok state [expr {$ok ? "!disabled" : "disabled"}]
    rnPreview $top
}

# Duplo clique: mostra a ocorrência no editor.
proc qc::rnOpen {top} {
    variable RN
    set it [$top.lf.tv focus]
    if {![regexp {^o(\d+)\.(\d+)$} $it -> i k]} {return}
    lassign [lindex $RN($top,src) $i] f w
    lassign [lindex $RN($top,src) $i 4 $k] l c
    navPush
    if {$w ne "" && [winfo exists $w]} {
        activateTab $w
    } elseif {$f ne ""} {
        openFile $f
        if {$::qc::file ne $f} {return}
    } else {
        return
    }
    gotoLine $l $c
    $::qc::ed tag add sel $l.$c "$l.$c + [string length $RN($top,name)] chars"
    raise $top
}

proc qc::rnApply {top} {
    variable RN
    if {[$top.act.ok instate disabled]} {return}
    set name $RN($top,name)
    set new $RN($top,new)
    set n [string length $name]
    set srcs [lmap s $RN($top,src) {
        lassign $s f w id data occ
        list $f $w $data [lmap o $occ {
            if {![lindex $o 2]} continue
            list {*}[lrange $o 0 1] $n $new
        }]
    }]
    destroy $top
    lassign [occApply $srcs "$name → $new"] nOcc nFile unsaved skipped
    set msg "Renomeado $name → $new: $nOcc ocorrência(s) em $nFile arquivo(s)"
    if {$unsaved} {append msg ", $unsaved aba(s) por salvar"}
    if {[llength $skipped]} {
        append msg "   —   não alterados (mudaram nesse meio tempo): [join $skipped {, }]"
    }
    set ::qc::status $msg
}

# Aplica trocas em vários arquivos. srcs = {arquivo aba texto trocas}, com
# texto = o conteúdo em que as trocas foram calculadas e troca = {linha col
# nCaracteres novo} (novo sem quebra de linha). Abas abertas mudam no buffer
# (um Ctrl+Z por aba, nada é salvo); os demais arquivos são gravados. Um
# arquivo/aba que mudou desde então fica de fora. Guarda o desfazer em rnUndo.
# Devolve {nTrocas nArquivos nAbas pulados}.
proc qc::occApply {srcs label} {
    variable rnUndo
    set undo {}
    set nOcc 0
    set skipped {}
    set unsaved 0
    foreach s $srcs {
        lassign $s f w data reps
        if {![llength $reps]} {continue}
        if {$w eq "" && $f ne ""} {set w [tabForFile $f]}
        # da direita para a esquerda: as colunas das anteriores não mudam
        set reps [lsort -decreasing -integer -index 1 $reps]
        set out [occReplace $data $reps]
        set lb [expr {$f eq "" ? "Sem título" : [file tail $f]}]
        if {$w ne "" && [winfo exists $w]} {
            if {[$w get 1.0 end-1c] ne $data} {lappend skipped $lb; continue}
            $w edit separator
            $w configure -autoseparators 0
            foreach r $reps {
                lassign $r l c n new
                $w delete $l.$c "$l.$c + $n chars"
                if {$new ne ""} {$w insert $l.$c $new}
            }
            $w configure -autoseparators 1
            $w edit separator
            gitSched $w 0
            incr unsaved
            lappend undo [list $f $w $data $out]
        } else {
            if {[catch {readFile $f} cur] || $cur ne $data} {lappend skipped $lb; continue}
            if {[catch {writeFile $f $out}]} {lappend skipped $lb; continue}
            projIndexFile $f
            lappend undo [list $f "" $data $out]
        }
        incr nOcc [llength $reps]
    }
    if {[llength $undo]} {
        set rnUndo [list $label $undo]
        .mb.edit entryconfigure "Desfazer em arquivos*" -state normal \
            -label "Desfazer em arquivos ($label)"
    }
    unusedSched
    return [list $nOcc [llength $undo] $unsaved $skipped]
}

# Texto com as trocas {linha col n novo} feitas (ordenadas da direita para a
# esquerda dentro de cada linha).
proc qc::occReplace {data reps} {
    set lines [split $data \n]
    foreach r $reps {
        lassign $r l c n new
        set i [expr {$l - 1}]
        lset lines $i [string replace [lindex $lines $i] $c [expr {$c + $n - 1}] $new]
    }
    return [join $lines \n]
}

# Volta a última renomeação/substituição nos arquivos/abas que não mudaram
# depois dela.
proc qc::rnUndoLast {} {
    variable rnUndo
    if {![llength $rnUndo]} {
        set ::qc::status "Nenhuma renomeação/substituição para desfazer"
        return
    }
    lassign $rnUndo lb items
    set n 0
    set skipped {}
    foreach it $items {
        lassign $it f w before after
        if {$w eq "" && $f ne ""} {set w [tabForFile $f]}
        if {$w ne "" && [winfo exists $w]} {
            if {[$w get 1.0 end-1c] eq $after} {
                edReplace $w $before
                incr n
                continue
            }
        } elseif {$f ne "" && ![catch {readFile $f} cur] && $cur eq $after} {
            if {![catch {writeFile $f $before}]} {
                projIndexFile $f
                incr n
                continue
            }
        }
        lappend skipped [expr {$f eq "" ? "(sem título)" : [file tail $f]}]
    }
    set rnUndo {}
    .mb.edit entryconfigure "Desfazer em arquivos*" -state disabled -label "Desfazer em arquivos"
    set msg "Desfeito ($lb) em $n arquivo(s)"
    if {[llength $skipped]} {append msg "   —   mudaram depois, ficaram: [join $skipped {, }]"}
    set ::qc::status $msg
    unusedSched
}

# ---------------------------------------------------------------------------
# Ir para arquivo / símbolo (Ctrl+P, Ctrl+Shift+N, Ctrl+Alt+N)
# ---------------------------------------------------------------------------
# Lista que filtra enquanto se digita, com as letras na ordem ("rnap" acha
# "rnApply.tcl"). Sem nada digitado: abas abertas e recentes. "nome:12" abre
# na linha 12; com "/" casa o caminho inteiro; começando com "@" procura nos
# nomes definidos (proc, def, função…) das abas e da pasta. Ordem: nome
# igual, começo do nome, trecho seguido, letras espalhadas; abertos e
# recentes antes; nomes e caminhos curtos antes.

namespace eval qc {
    variable FL ;# arquivos da pasta: FL(root) FL(time) FL(abs) FL(rel) FL(tail)
    array set FL {root "" time 0 abs {} rel {} tail {}}
    variable QO ;# janela .qo
    array set QO {q "" rows {} cur 0 line "" after "" syms ""}
}

# Todos os arquivos da pasta aberta (inclusive ocultos; fora pastas ocultas e
# as de acSkipDirs), guardados por 5 s.
proc qc::projAllFiles {} {
    variable FL
    variable cfg
    variable acSkipDirs
    set root $cfg(folder)
    if {$root eq "" || ![file isdirectory $root]} {
        array set FL {root "" time 0 abs {} rel {} tail {}}
        return {}
    }
    if {$FL(root) eq $root && [clock milliseconds] - $FL(time) < 5000} {return $FL(abs)}
    set n [string length $root]
    set abs {}
    set dirs [list $root]
    set nd 0
    while {[llength $dirs] && [llength $abs] < 50000 && [incr nd] < 20000} {
        set dirs [lassign $dirs d]
        foreach p [lsort [glob -nocomplain -directory $d -types d *]] {
            set rel [string range $p $n+1 end]
            if {[file tail $p] ni $acSkipDirs && $rel ni $acSkipDirs} {lappend dirs $p}
        }
        lappend abs {*}[lsort [concat [glob -nocomplain -directory $d -types f *] \
            [glob -nocomplain -directory $d -types {f hidden} *]]]
    }
    set FL(root) $root
    set FL(time) [clock milliseconds]
    set FL(abs) $abs
    set FL(rel) [lmap p $abs {string range $p $n+1 end}]
    set FL(tail) [lmap p $abs {file tail $p}]
    return $abs
}

# Quão bem s casa a consulta q (minúsculas): {classe posições}; classe 0 =
# igual, 1 = começo, 2 = trecho seguido, 3 = letras espalhadas, -1 = não casa.
proc qc::fzScore {s q} {
    set l [string tolower $s]
    set n [string length $q]
    set i [string first $q $l]
    if {$i >= 0} {
        set pos {}
        for {set k 0} {$k < $n} {incr k} {lappend pos [expr {$i + $k}]}
        return [list [expr {$l eq $q ? 0 : $i == 0 ? 1 : 2}] $pos]
    }
    set pos {}
    set j 0
    foreach ch [split $q ""] {
        set j [string first $ch $l $j]
        if {$j < 0} {return {-1 {}}}
        lappend pos $j
        incr j
    }
    return [list 3 $pos]
}

proc qc::fzRe {q} {
    join [lmap c [split $q ""] {reQuote $c}] .*
}

proc qc::quickOpen {{prefix ""}} {
    variable QO
    variable C
    set top .qo
    set QO(syms) ""
    if {![winfo exists $top]} {
        toplevel $top -background $C(ui)
        wm withdraw $top
        wm transient $top .
        set w 680
        set x [expr {[winfo rootx .] + max(0, ([winfo width .] - $w) / 2)}]
        wm geometry $top ${w}x440+$x+[expr {[winfo rooty .] + 70}]
        set f [ttk::frame $top.f -padding 8]
        ttk::entry $f.e -textvariable ::qc::QO(q) -font QcMono
        ttk::label $f.h -foreground $C(gutfg) \
            -text "nome   nome:linha   pasta/nome   @símbolo      ↑↓ Enter Esc"
        set t [text $f.t -background $C(edbg) -foreground $C(edfg) -wrap none -bd 0 \
            -highlightthickness 0 -padx 6 -pady 4 -cursor arrow -insertwidth 0 \
            -spacing1 2 -spacing3 2 -state disabled -font TkDefaultFont]
        catch {font create QcUiB {*}[font actual TkDefaultFont] -weight bold}
        $t tag configure hit -font QcUiB -foreground [expr {[info exists C(defname)]
            ? $C(defname) : "#ffc66d"}]
        $t tag configure muted -foreground $C(gutfg)
        $t tag configure cur -background $C(sel)
        ttk::label $f.n -foreground $C(gutfg)
        pack $f.e -fill x
        pack $f.h -fill x -pady {2 4}
        pack $f.n -side bottom -fill x
        pack $t -fill both -expand 1
        pack $f -fill both -expand 1
        bind $f.e <KeyRelease> {
            if {"%K" ni {Up Down Prior Next Return KP_Enter Escape}} {qc::qoSched}
        }
        bind $f.e <Down> {qc::qoMove 1; break}
        bind $f.e <Up> {qc::qoMove -1; break}
        bind $f.e <Next> {qc::qoMove 10; break}
        bind $f.e <Prior> {qc::qoMove -10; break}
        bind $f.e <Return> {qc::qoOpen; break}
        bind $f.e <KP_Enter> {qc::qoOpen; break}
        bind $top <Escape> [list destroy $top]
        bind $t <ButtonRelease-1> {qc::qoClick %x %y}
        bind $t <MouseWheel> {%W yview scroll [expr {-%D / 120}] units}
        bind $top <FocusOut> {after 150 qc::qoAutoClose}
    }
    wm title $top [expr {$prefix eq "@" ? "Ir para símbolo" : "Ir para arquivo"}]
    set QO(q) $prefix
    qoUpdate
    wm deiconify $top
    raise $top
    focus $top.f.e
    $top.f.e icursor end
    $top.f.e selection clear
    return $top
}

# Fecha a janela quando o foco vai para outra janela do programa.
proc qc::qoAutoClose {} {
    set f [focus]
    if {[winfo exists .qo] && $f ne "" && ![string match .qo* $f]} {destroy .qo}
}

proc qc::qoSched {} {
    variable QO
    after cancel $QO(after)
    set QO(after) [after 40 qc::qoUpdate]
}

proc qc::qoUpdate {} {
    variable QO
    if {![winfo exists .qo]} {return}
    set q [string trim $QO(q)]
    set QO(line) ""
    regexp {^(.*?):(\d+)$} $q -> q QO(line)
    set q [string tolower [string map {" " ""} $q]]
    if {[string index $q 0] eq "@"} {
        set QO(rows) [qoSymbols [string range $q 1 end]]
    } else {
        set QO(rows) [qoFiles $q]
    }
    set QO(cur) 0
    qoDraw
}

# Linhas: {rótulo posições detalhe alvo}; alvo = {file arquivo} ou
# {def arquivo aba linha col}.
proc qc::qoFiles {q} {
    variable FL
    variable cfg
    variable TB
    projAllFiles
    set root $FL(root)
    set n [string length $root]
    # abertos e recentes vêm antes
    set boost [dict create]
    foreach w $::qc::tabs {
        if {$TB($w,file) ne ""} {dict set boost $TB($w,file) 1}
    }
    foreach f $cfg(recent) {dict set boost $f 1}
    set rel [list apply {{root n f} {
        expr {$root ne "" && [string first $root/ $f] == 0 ? [string range $f $n+1 end] : $f}
    }} $root $n]
    if {$q eq ""} {
        set out {}
        foreach f [dict keys $boost] {
            if {$f eq $::qc::file || ![file isfile $f]} {continue}
            lappend out [list [file tail $f] {} [file dirname [{*}$rel $f]] [list file $f]]
        }
        return [lrange $out 0 99]
    }
    set path [expr {[string first / $q] >= 0}]
    set list [expr {$path ? $FL(rel) : $FL(tail)}]
    set idx [lsearch -all -regexp -nocase $list [fzRe $q]]
    set sc {}
    foreach i [lrange $idx 0 9999] {
        set s [lindex $list $i]
        lassign [fzScore $s $q] cls pos
        if {$cls < 0} {continue}
        set f [lindex $FL(abs) $i]
        lappend sc [list $cls [expr {![dict exists $boost $f]}] [string length $s] \
            [string length [lindex $FL(rel) $i]] $i $pos]
    }
    # arquivos abertos fora da pasta também valem
    foreach f [dict keys $boost] {
        if {$root ne "" && [string first $root/ $f] == 0} {continue}
        lassign [fzScore [file tail $f] $q] cls pos
        if {$cls >= 0 && !$path && [file isfile $f]} {
            lappend sc [list $cls 0 [string length [file tail $f]] 999 $f $pos]
        }
    }
    foreach k {3 2 1 0} {set sc [lsort -integer -index $k $sc]}
    set out {}
    foreach e [lrange $sc 0 99] {
        lassign $e - - - - i pos
        if {[string is integer -strict $i]} {
            set f [lindex $FL(abs) $i]
            set r [lindex $FL(rel) $i]
        } else {
            set f $i
            set r $f
        }
        if {$path} {
            lappend out [list $r $pos "" [list file $f]]
        } else {
            set d [file dirname $r]
            lappend out [list [file tail $f] $pos [expr {$d eq "." ? "" : $d}] [list file $f]]
        }
    }
    return $out
}

# Definições das abas (lidas agora) e da pasta (índice DX), guardadas
# enquanto a janela está aberta: {nome arquivo aba linha col}.
proc qc::qoSymList {} {
    variable QO
    variable DX
    variable TB
    if {$QO(syms) ne ""} {return $QO(syms)}
    set out {}
    set seen [dict create]
    foreach w $::qc::tabs {
        set f $TB($w,file)
        if {$f ne ""} {dict set seen $f 1}
        foreach d [defsIn [$w get 1.0 end-1c] [edLang $w]] {
            lassign $d name l c
            lappend out [list $name $f $w $l $c]
        }
    }
    foreach f [array names DX] {
        if {[dict exists $seen $f]} {continue}
        foreach d $DX($f) {
            lassign $d name l c
            lappend out [list $name $f "" $l $c]
        }
    }
    set QO(syms) $out
    return $out
}

proc qc::qoSymbols {q} {
    variable cfg
    set root $cfg(folder)
    set all [qoSymList]
    if {$q eq ""} {
        # sem consulta: as do arquivo atual, em ordem
        set sc {}
        foreach s $all {
            if {[lindex $s 2] eq $::qc::ed} {lappend sc [list 0 0 [lindex $s 3] 0 $s {}]}
        }
    } else {
        set re [fzRe $q]
        set sc {}
        foreach s $all {
            set name [defKey [lindex $s 0]]
            if {![regexp -nocase -- $re $name]} {continue}
            lassign [fzScore $name $q] cls pos
            set off [expr {[string length [lindex $s 0]] - [string length $name]}]
            lappend sc [list $cls [expr {[lindex $s 2] ne $::qc::ed}] \
                [string length $name] 0 $s [lmap p $pos {expr {$p + $off}}]]
        }
        foreach k {2 1 0} {set sc [lsort -integer -index $k $sc]}
    }
    set out {}
    foreach e [lrange $sc 0 99] {
        lassign $e - - - - s pos
        lassign $s name f w l c
        if {$f eq ""} {
            set where "Sem título:$l"
        } elseif {$root ne "" && [string first $root/ $f] == 0} {
            set where [string range $f [string length $root]+1 end]:$l
        } else {
            set where [file tail $f]:$l
        }
        lappend out [list $name $pos $where [list def $f $w $l $c]]
    }
    return $out
}

proc qc::qoDraw {} {
    variable QO
    set t .qo.f.t
    $t configure -state normal
    $t delete 1.0 end
    foreach r $QO(rows) {
        lassign $r lb pos det
        set prev -2
        set seg ""
        set chars [split $lb ""]
        set hits [lsort -integer -unique $pos]
        set i 0
        foreach ch $chars {
            set h [expr {$i in $hits}]
            if {$i > 0 && $h != $prev} {
                $t insert end $seg [expr {$prev ? "hit" : ""}]
                set seg ""
            }
            append seg $ch
            set prev $h
            incr i
        }
        if {$seg ne ""} {$t insert end $seg [expr {$prev == 1 ? "hit" : ""}]}
        if {$det ne ""} {$t insert end "    $det" muted}
        $t insert end \n
    }
    $t configure -state disabled
    set n [llength $QO(rows)]
    .qo.f.n configure -text [expr {$n == 0 ? "Nada encontrado"
        : $n >= 100 ? "100+ resultados" : "$n resultado(s)"}]
    qoMove 0
}

proc qc::qoMove {d} {
    variable QO
    set n [llength $QO(rows)]
    set t .qo.f.t
    $t tag remove cur 1.0 end
    if {!$n} {return}
    set QO(cur) [expr {max(0, min($n - 1, $QO(cur) + $d))}]
    set l [expr {$QO(cur) + 1}]
    $t tag add cur $l.0 $l.0+1l
    $t see $l.0
}

proc qc::qoClick {x y} {
    variable QO
    set l [lindex [split [.qo.f.t index @$x,$y] .] 0]
    if {$l < 1 || $l > [llength $QO(rows)]} {return}
    set QO(cur) [expr {$l - 1}]
    qoOpen
}

proc qc::qoOpen {} {
    variable QO
    set r [lindex $QO(rows) $QO(cur)]
    if {![llength $r]} {return}
    set line $QO(line)
    destroy .qo
    lassign [lindex $r 3] kind f w l c
    navPush
    if {$kind eq "def"} {
        if {$w ne "" && [winfo exists $w]} {activateTab $w} else {
            openFile $f 1
            if {$::qc::file ne $f} {return}
        }
        gotoLine $l $c
        return
    }
    openFile $f 1
    if {$::qc::file ne $f} {return}
    if {$line ne ""} {gotoLine $line}
    focus $::qc::ed
}

# ---------------------------------------------------------------------------
# Procurar (e substituir) em arquivos (Ctrl+Shift+P)
# ---------------------------------------------------------------------------
# Procura nas abas abertas e em todos os arquivos de texto da pasta (até
# 4 MB; binários ficam de fora), em segundo plano, em pedaços de ~15 ms; a
# lista vai enchendo enquanto procura. "Arquivos" filtra pelos nomes
# (ex.: "*.tcl *.md", "!*.min.js" exclui). Com "Substituir por" marcado, cada
# ocorrência/arquivo ganha uma caixa e "Substituir marcados" troca só essas
# (como a renomeação: abas no buffer, os outros no disco; Editar > Desfazer
# em arquivos volta). Com regex, a troca aceita & e \1…\9.
#   FF(src) = {arquivo aba texto ocorrências}, ocorrência = {linha col n marcada}

namespace eval qc {
    variable FF
    array set FF {pat "" rep "" case 0 word 0 regex 0 mask "" replace 0 after ""
        gen 0 src {} queue {} hits 0 re "" opts {} sregex 0 done 1 nfiles 0 step 1}
    variable ffMaxHits 5000
    variable ffBinExt {.png .jpg .jpeg .gif .bmp .ico .webp .pdf .zip .gz .tgz .xz .bz2
        .7z .rar .jar .war .class .so .o .a .dll .exe .bin .woff .woff2 .ttf .otf .mp3
        .mp4 .wav .ogg .avi .mov .db .sqlite .pyc}
}

proc qc::findInFiles {} {
    variable FF
    variable C
    variable ed
    set top .ff
    # texto selecionado (uma linha) ou a palavra do cursor
    set pre ""
    if {[llength [$ed tag ranges sel]]} {
        set s [$ed get sel.first sel.last]
        if {[string first \n $s] < 0} {set pre $s}
    } else {
        set wd [wordAt insert 1]
        if {[llength $wd]} {set pre [lindex $wd 0]}
    }
    if {$pre ne ""} {
        set FF(pat) $pre
        if {$FF(regex)} {set FF(pat) [reQuote $pre]}
    }
    if {[winfo exists $top]} {
        wm deiconify $top
        raise $top
        focus $top.b.e
        $top.b.e selection range 0 end
        ffRun
        return $top
    }
    rnImages
    toplevel $top -background $C(ui)
    wm withdraw $top
    wm title $top "Procurar em arquivos  —  qconsole"
    wm geometry $top 1000x680+[expr {[winfo rootx .] + 60}]+[expr {[winfo rooty .] + 40}]
    wm minsize $top 520 320

    set b [ttk::frame $top.b -padding {8 8 8 2}]
    ttk::label $b.l -text "Procurar:" -width 15
    ttk::entry $b.e -textvariable ::qc::FF(pat) -font QcMono
    foreach {k lb} {case Aa word Palavra regex .*} {
        ttk::checkbutton $b.$k -text $lb -variable ::qc::FF($k) -command qc::ffSched \
            -takefocus 0
    }
    pack $b.l -side left
    pack $b.e -side left -fill x -expand 1 -padx {0 6}
    pack $b.case $b.word $b.regex -side left -padx {4 0}
    set r [ttk::frame $top.r -padding {8 2 8 2}]
    ttk::checkbutton $r.on -text "Substituir por:" -width 14 -variable ::qc::FF(replace) \
        -command qc::ffMode -takefocus 0
    ttk::entry $r.e -textvariable ::qc::FF(rep) -font QcMono
    ttk::label $r.ml -text "Arquivos:"
    ttk::entry $r.m -textvariable ::qc::FF(mask) -width 18
    pack $r.on -side left
    pack $r.e -side left -fill x -expand 1 -padx {0 6}
    pack $r.ml -side left -padx {4 4}
    pack $r.m -side left
    ttk::label $top.info -padding {8 2 8 4}
    pack $b $r $top.info -side top -fill x

    set bb [ttk::frame $top.act -padding {8 4 8 8}]
    ttk::label $bb.h -foreground $C(gutfg) \
        -text "Clique: mostra embaixo, onde dá para editar e salvar (Ctrl+S)   Enter/duplo clique: abre na aba"
    ttk::button $bb.close -text "Fechar" -command qc::ffClose
    ttk::button $bb.ok -text "Substituir marcados" -command qc::ffApply
    pack $bb.h -side left
    pack $bb.close $bb.ok -side right -padx {4 0}
    pack $bb -side bottom -fill x

    ttk::panedwindow $top.pw -orient vertical
    set lf [ttk::frame $top.lf]
    set tv [ttk::treeview $lf.tv -show tree -selectmode browse \
        -yscrollcommand [list $lf.sy set]]
    ttk::scrollbar $lf.sy -orient vertical -command [list $tv yview]
    grid $tv $lf.sy -sticky nsew
    grid columnconfigure $lf 0 -weight 1
    grid rowconfigure $lf 0 -weight 1
    # embaixo: o arquivo num editor de verdade (pf.eN, ver ffPvShow) ou, no
    # modo substituir, a prévia antes/depois (pf.t)
    set pf [ttk::frame $top.pf]
    set pv [text $pf.t -background $C(edbg) -foreground $C(edfg) -font QcMono -wrap none \
        -bd 0 -highlightthickness 0 -padx 8 -pady 6 -cursor arrow -insertwidth 0 \
        -height 9 -state disabled]
    $pv tag configure muted -foreground $C(gutfg)
    $pv tag configure cur -background [blend $C(edfg) $C(edbg) 0.06]
    $pv tag configure old -background [blend #c0504d $C(edbg) 0.45]
    $pv tag configure hit -background [blend #d0a020 $C(edbg) 0.40]
    $pv tag configure new -background [blend $C(gitadd) $C(edbg) 0.45]
    ttk::frame $pf.head -style Head.TFrame
    ttk::label $pf.head.l -style Head.TLabel -anchor w
    ttk::button $pf.head.o -text "Abrir na aba" -style Head.TButton -takefocus 0 \
        -command qc::ffOpen
    pack $pf.head.o -side right
    pack $pf.head.l -side left -fill x -expand 1 -padx {6 0}
    ttk::label $pf.msg -anchor center -foreground $C(gutfg) -background $C(edbg)
    $top.pw add $lf -weight 2
    $top.pw add $pf -weight 3
    pack $top.pw -fill both -expand 1 -padx 8
    array set FF {pvOwn 0 pvAfter "" pvShown 0 pvFiller ""}
    ffPvMode msg

    bind $b.e <KeyRelease> {if {"%K" ni {Return KP_Enter Escape Down}} {qc::ffSched}}
    bind $b.e <Return> {qc::ffRun; break}
    bind $b.e <Down> [list focus $tv]
    bind $r.m <KeyRelease> {if {"%K" ni {Return KP_Enter Escape}} {qc::ffSched}}
    bind $r.m <Return> {qc::ffRun; break}
    bind $r.e <KeyRelease> {qc::ffPreview}
    bind $tv <<TreeviewSelect>> qc::ffPreview
    bind $tv <ButtonPress-1> {qc::ffClick %x %y}
    bind $tv <Double-1> qc::ffOpen
    bind $tv <Return> qc::ffOpen
    bind $tv <space> {qc::ffToggle {}}
    # atalhos globais (Ctrl+S…) também nesta janela; Esc no editor de baixo
    # é dele (fecha a busca da aba, o autocompletar…)
    foreach {seq cmd} $::qc::globalKeys {catch {bind $top $seq $cmd}}
    bind $top <Escape> {if {![string match .ff.pf.e* [focus]]} {qc::ffClose}}
    wm protocol $top WM_DELETE_WINDOW qc::ffClose
    bind $top <Destroy> {if {"%W" eq ".ff"} {incr ::qc::FF(gen); set ::qc::FF(src) {}}}

    ffMode
    wm deiconify $top
    raise $top
    focus $b.e
    $b.e selection range 0 end
    $b.e icursor end
    ffRun
    return $top
}

proc qc::ffMode {} {
    variable FF
    set top .ff
    if {$FF(replace)} {
        ffPvRelease
        $top.r.e state !disabled
        pack $top.act.ok -side right -padx {4 0} -before $top.act.close
    } else {
        $top.r.e state disabled
        pack forget $top.act.ok
    }
    set tv $top.lf.tv
    set i 0
    foreach s $FF(src) {
        ffMarks $i
        incr i
    }
    ffInfo
    ffPreview
}

proc qc::ffSched {} {
    variable FF
    after cancel $FF(after)
    set FF(after) [after 300 qc::ffRun]
}

# Começa a busca (cancelando a anterior).
proc qc::ffRun {} {
    variable FF
    variable cfg
    variable TB
    after cancel $FF(after)
    set gen [incr FF(gen)]
    set top .ff
    if {![winfo exists $top]} {return}
    set tv $top.lf.tv
    $tv delete [$tv children {}]
    set FF(src) {}
    set FF(hits) 0
    set FF(queue) {}
    set FF(done) 1
    if {$FF(pat) eq ""} {ffInfo; ffPreview; return}
    set p [expr {$FF(regex) ? $FF(pat) : [reQuote $FF(pat)]}]
    if {$FF(word)} {set p "\\y(?:$p)\\y"}
    set FF(opts) [expr {$FF(case) ? {} : {-nocase}}]
    if {[catch {regexp {*}$FF(opts) -- $p ""} err]} {
        $top.info configure -text "Regex inválida: $err" -foreground #c0504d
        ffPreview
        return
    }
    set FF(re) $p
    set FF(step) [expr {[lindex [regexp -about -- $p] 0] + 1}]
    set FF(sregex) $FF(regex)
    # máscara: padrões separados por espaço/vírgula; "!" exclui
    set inc {}
    set exc {}
    foreach m [split [string map {, " "} $FF(mask)] " "] {
        if {$m eq ""} {continue}
        if {[string index $m 0] eq "!"} {lappend exc [string range $m 1 end]} else {lappend inc $m}
    }
    set root $cfg(folder)
    set seen [dict create]
    set q {}
    foreach w $::qc::tabs {
        set f $TB($w,file)
        if {$w ne $::qc::ed && $root ne "" && ($f eq "" || [string first $root/ $f] != 0)} {
            continue
        }
        if {$f ne ""} {dict set seen $f 1}
        if {[ffMaskOk [expr {$f eq "" ? "" : [file tail $f]}] $inc $exc]} {lappend q [list $f $w]}
    }
    foreach f [projAllFiles] {
        if {![dict exists $seen $f] && [ffMaskOk [file tail $f] $inc $exc]} {lappend q [list $f ""]}
    }
    set FF(queue) $q
    set FF(done) 0
    set FF(nfiles) [llength $q]
    $top.info configure -text "Procurando…" -foreground ""
    # tclint-disable-next-line command-args
    set FF(after) [after 0 [list qc::ffStep $gen]]
}

proc qc::ffMaskOk {tail inc exc} {
    foreach m $exc {if {[string match -nocase $m $tail]} {return 0}}
    if {![llength $inc]} {return 1}
    if {$tail eq ""} {return 0}
    foreach m $inc {if {[string match -nocase $m $tail]} {return 1}}
    return 0
}

# Um pedaço da busca (~15 ms); reagenda a si mesmo até terminar.
proc qc::ffStep {gen} {
    variable FF
    variable ffMaxHits
    variable ffBinExt
    if {$gen != $FF(gen) || ![winfo exists .ff]} {return}
    set t0 [clock milliseconds]
    while {[llength $FF(queue)] && [clock milliseconds] - $t0 < 15} {
        if {$FF(hits) >= $ffMaxHits} {set FF(queue) {}; break}
        set FF(queue) [lassign $FF(queue) item]
        lassign $item f w
        if {$w ne ""} {
            if {![winfo exists $w]} {continue}
            set data [$w get 1.0 end-1c]
        } else {
            if {[string tolower [file extension $f]] in $ffBinExt} {continue}
            if {[catch {file size $f} sz] || $sz > 4000000} {continue}
            if {[catch {readFile $f} data]} {continue}
            if {[string first \0 [string range $data 0 8000]] >= 0} {continue}
        }
        if {![regexp {*}$FF(opts) -- $FF(re) $data]} {continue}
        set occ {}
        set ln 0
        foreach line [split $data \n] {
            incr ln
            # com grupos na regex, -inline traz também os intervalos deles
            set all [regexp {*}$FF(opts) -all -inline -indices -- $FF(re) $line]
            for {set i 0} {$i < [llength $all]} {incr i $FF(step)} {
                lassign [lindex $all $i] a z
                if {$z < $a} {continue}
                lappend occ [list $ln $a [expr {$z - $a + 1}] 1]
            }
        }
        if {![llength $occ]} {continue}
        lappend FF(src) [list $f $w $data $occ]
        incr FF(hits) [llength $occ]
        ffAddFile [expr {[llength $FF(src)] - 1}]
    }
    if {[llength $FF(queue)]} {
        # tclint-disable-next-line command-args
        set FF(after) [after 1 [list qc::ffStep $gen]]
    } else {
        set FF(done) 1
    }
    ffInfo
    set tv .ff.lf.tv
    if {[$tv focus] eq "" && [llength $FF(src)]} {
        $tv focus o0.0
        $tv selection set o0.0
    }
}

# Põe o arquivo i da busca na lista.
proc qc::ffAddFile {i} {
    variable FF
    variable cfg
    set tv .ff.lf.tv
    lassign [lindex $FF(src) $i] f w data occ
    set root $cfg(folder)
    if {$f eq ""} {
        set lb "Sem título"
    } elseif {$root ne "" && [string first $root/ $f] == 0} {
        set lb [string range $f [string length $root]+1 end]
    } else {
        set lb $f
    }
    if {$w ne "" && [$w edit modified]} {append lb "  •"}
    $tv insert {} end -id f$i -text "$lb   ([llength $occ])" -open 1
    set lines [split $data \n]
    set k 0
    foreach o $occ {
        lassign $o l c n
        set raw [lindex $lines $l-1]
        # linhas compridas: um trecho em volta do casamento
        if {[string length $raw] > 160} {
            set a [expr {max(0, $c - 60)}]
            set raw "[expr {$a ? "…" : ""}][string range $raw $a [expr {$a + 159}]]…"
        }
        $tv insert f$i end -id o$i.$k -text [format "%5d   %s" $l \
            [string trim [string map {\t "    "} $raw]]]
        incr k
    }
    ffMarks $i
}

# Caixas do arquivo i (só no modo substituir).
proc qc::ffMarks {i} {
    variable FF
    set tv .ff.lf.tv
    set occ [lindex $FF(src) $i 3]
    set n 0
    set k 0
    foreach o $occ {
        set on [lindex $o 3]
        incr n $on
        $tv item o$i.$k -image [expr {!$FF(replace) ? "" : $on ? "qcChkOn" : "qcChkOff"}]
        incr k
    }
    $tv item f$i -image [expr {!$FF(replace) ? ""
        : $n == 0 ? "qcChkOff" : $n == [llength $occ] ? "qcChkOn" : "qcChkPart"}]
}

proc qc::ffInfo {} {
    variable FF
    variable ffMaxHits
    set top .ff
    if {![winfo exists $top]} {return}
    if {$FF(pat) eq ""} {
        $top.info configure -text "Digite o que procurar" -foreground ""
        $top.act.ok state disabled
        return
    }
    set nf [llength $FF(src)]
    set marked 0
    foreach s $FF(src) {incr marked [llength [lsearch -all -index 3 [lindex $s 3] 1]]}
    set msg "$FF(hits) ocorrência(s) em $nf arquivo(s)"
    if {!$FF(done)} {
        append msg "   —   procurando… ([expr {$FF(nfiles) - [llength $FF(queue)]}]/$FF(nfiles))"
    } elseif {$FF(hits) >= $ffMaxHits} {
        append msg "   —   parou em $ffMaxHits; refine a busca"
    }
    if {$FF(replace)} {append msg "   —   $marked marcada(s)"}
    $top.info configure -text $msg -foreground ""
    $top.act.ok state [expr {$FF(done) && $marked ? "!disabled" : "disabled"}]
}

proc qc::ffClick {x y} {
    variable FF
    if {!$FF(replace)} {return}
    set tv .ff.lf.tv
    set it [$tv identify item $x $y]
    if {$it eq "" || [$tv identify element $x $y] ne "image"} {return}
    ffToggle $it
}

proc qc::ffToggle {it} {
    variable FF
    if {!$FF(replace)} {return}
    set tv .ff.lf.tv
    if {$it eq ""} {set it [$tv focus]}
    if {[regexp {^f(\d+)$} $it -> i]} {
        set occ [lindex $FF(src) $i 3]
        set v [expr {[llength [lsearch -all -index 3 $occ 1]] < [llength $occ]}]
        lset FF(src) $i 3 [lmap o $occ {lreplace $o 3 3 $v}]
    } elseif {[regexp {^o(\d+)\.(\d+)$} $it -> i k]} {
        lset FF(src) $i 3 $k 3 [expr {![lindex $FF(src) $i 3 $k 3]}]
    } else {
        return
    }
    ffMarks $i
    ffInfo
    ffPreview
}

# Texto que substitui o casamento m.
proc qc::ffRepFor {m} {
    variable FF
    if {!$FF(sregex)} {return $FF(rep)}
    if {[catch {regsub {*}$FF(opts) -- $FF(re) $m $FF(rep)} r]} {return $FF(rep)}
    return $r
}

proc qc::ffPreview {} {
    variable FF
    set top .ff
    if {![winfo exists $top]} {return}
    set tv $top.lf.tv
    set pv $top.pf.t
    if {!$FF(replace)} {
        after cancel $FF(pvAfter)
        set FF(pvAfter) [after 60 qc::ffPvShow]
        return
    }
    ffPvMode text
    set it [$tv focus]
    if {[regexp {^f(\d+)$} $it -> i]} {set it o$i.0}
    $pv configure -state normal
    $pv delete 1.0 end
    if {[regexp {^o(\d+)\.(\d+)$} $it -> i k] && $i < [llength $FF(src)]} {
        lassign [lindex $FF(src) $i] f w data occ
        lassign [lindex $occ $k] l c n on
        set lines [split $data \n]
        for {set j [expr {max(1, $l - 3)}]} {$j <= min([llength $lines], $l + 3)} {incr j} {
            set raw [lindex $lines $j-1]
            set ln [format "%5d  " $j]
            if {$j != $l} {
                $pv insert end $ln muted "  [string map {\t "    "} $raw]\n"
                continue
            }
            set pre [string map {\t "    "} [string range $raw 0 $c-1]]
            set m [string range $raw $c [expr {$c + $n - 1}]]
            set post [string map {\t "    "} [string range $raw $c+$n end]]
            if {$FF(replace) && $on} {
                $pv insert end $ln muted "- $pre" cur $m {cur old} "$post\n" cur
                $pv insert end "       " muted "+ $pre" cur [ffRepFor $m] {cur new} "$post\n" cur
            } else {
                $pv insert end $ln muted "  $pre" cur $m {cur hit} "$post\n" cur
                if {$FF(replace)} {
                    $pv insert end "       " muted "  (desmarcada: fica como está)\n" muted
                }
            }
        }
    }
    $pv configure -state disabled
}

# Enter/duplo clique: abre a ocorrência na barra de abas (a janela continua
# aberta). Se o arquivo está na prévia, a aba dela vai para a barra.
proc qc::ffOpen {} {
    variable FF
    set tv .ff.lf.tv
    set it [$tv focus]
    if {[regexp {^f(\d+)$} $it -> i]} {set it o$i.0}
    if {![regexp {^o(\d+)\.(\d+)$} $it -> i k]} {return}
    lassign [lindex $FF(src) $i] f w
    lassign [lindex $FF(src) $i 3 $k] l c n
    set w [edResolve $w]
    set e [ffPvEd]
    navPush
    if {$e ne "" && ($e eq $w || ($f ne "" && $::qc::TB($e,file) eq [file normalize $f]))} {
        dock $e
    } elseif {$w ne "" && [winfo exists $w]} {
        activateTab $w
    } elseif {$f ne ""} {
        openFile $f
        if {$::qc::file ne [file normalize $f]} {return}
    } else {
        return
    }
    gotoLine $l $c
    $::qc::ed tag add sel $l.$c "$l.$c + $n chars"
}

# --- prévia editável ---------------------------------------------------------
# O resultado selecionado aparece embaixo num editor de verdade (.ff.pf.eN,
# montado por hostBuild como o da divisão): destaque, Ctrl+S, desfazer.
# Arquivo já aberto numa aba da barra: a própria aba é emprestada (mesmo
# conteúdo e desfazer) e volta para a barra quando a prévia muda de arquivo.
# Arquivo fechado: abre numa aba só da prévia (FF(pvOwn)), que some ao mudar
# de arquivo — ou vai para a barra, se foi alterada e não salva. A troca de
# arquivo não tira o foco da lista (activateTab quiet).

proc qc::ffPvEd {} {
    variable FF
    expr {[info exists FF(pvHost)] && [winfo exists $FF(pvHost).t] ? "$FF(pvHost).t" : ""}
}

# O que aparece embaixo: text (prévia do substituir), ed (editor) ou msg.
proc qc::ffPvMode {mode {msg ""}} {
    set pf .ff.pf
    if {![winfo exists $pf]} {return}
    set e [ffPvEd]
    set h [expr {$e eq "" ? "" : [winfo parent $e]}]
    foreach w [list $pf.t $pf.head $h $pf.msg] {
        if {$w ne "" && [winfo exists $w]} {pack forget $w}
    }
    switch $mode {
        text {pack $pf.t -fill both -expand 1}
        ed {
            pack $pf.head -side top -fill x
            pack $h -side top -fill both -expand 1
        }
        default {
            $pf.msg configure -text [expr {$msg ne "" ? $msg
                : "Selecione um resultado para vê-lo (e editá-lo) aqui"}]
            pack $pf.msg -fill both -expand 1
        }
    }
}

proc qc::ffPvShow {} {
    variable FF
    variable TB
    set tv .ff.lf.tv
    if {![winfo exists $tv] || $FF(replace)} {return}
    set it [$tv focus]
    if {[regexp {^f(\d+)$} $it -> i]} {set it o$i.0}
    if {![regexp {^o(\d+)\.(\d+)$} $it -> i k] || $i >= [llength $FF(src)]} {
        ffPvRelease
        ffPvMode msg
        return
    }
    lassign [lindex $FF(src) $i] f w
    lassign [lindex $FF(src) $i 3 $k] l c n
    if {$f ne ""} {set f [file normalize $f]}
    set w [edResolve $w]
    set e [ffPvEd]
    # arquivo: compara pelo caminho; aba sem título: pela aba
    if {$e eq "" || ($f ne "" ? $TB($e,file) ne $f : $e ne $w)} {
        ffPvRelease
        set e [ffPvLoad $f $w]
        if {$e eq ""} {return}
    }
    # a ocorrência selecionada, a um terço da altura
    $e tag remove sel 1.0 end
    $e mark set insert $l.$c
    $e tag add sel $l.$c "$l.$c + $n chars"
    $e see $l.$c
    set vis [expr {max(1, [winfo height $e] / max(1, [font metrics QcMono -linespace]))}]
    $e yview [expr {max(1, $l - $vis / 3)}].0
    if {$e eq $::qc::ed} {updateCursor}
}

# Põe o arquivo f (ou a aba w) na prévia; devolve o editor ("" se não deu).
proc qc::ffPvLoad {f w} {
    variable FF
    if {$w eq "" || ![winfo exists $w]} {set w [tabForFile $f]}
    # nome novo a cada vez: o caminho antigo continua apontando (moved) para
    # onde a aba foi depois
    set h .ff.pf.e[incr ::qc::tabSeq]
    if {$w ne ""} {
        if {[winfo parent $w] ne ".pw.ed"} {
            ffPvMode msg "[file tail $f] está aberto em outra janela (Enter leva até lá)"
            return ""
        }
        # a aba exibida na janela principal sai: lá fica a vizinha (ou uma
        # vazia, que some quando a aba voltar)
        set FF(pvShown) [expr {$w eq $::qc::dockCur}]
        set FF(pvFiller) ""
        if {$FF(pvShown)} {
            set docked [dockedTabs]
            set j [lsearch -exact $docked $w]
            set docked [lreplace $docked $j $j]
            if {![llength $docked]} {
                set FF(pvFiller) [newEditor]
                lappend docked $FF(pvFiller)
            }
            activateTab [lindex $docked [expr {min($j, [llength $docked] - 1)}]] 1
        }
        set own 0
    } else {
        if {$f eq "" || [catch {readFile $f} data]} {
            ffPvMode msg "Não foi possível ler [file tail $f]"
            return ""
        }
        if {[string index $data end] eq "\n"} {set data [string range $data 0 end-1]}
        set w [newEditor]
        set own 1
        set FF(pvShown) 0
        set FF(pvFiller) ""
    }
    if {$w eq $::qc::ed} {activateTab $::qc::dockCur 1}
    hostBuild $h $w
    set e $h.t
    set FF(pvHost) $h
    set FF(pvOwn) $own
    ffPvMode ed
    activateTab $e 1
    if {$own} {
        set ::qc::file $f
        set id [langForFile $f $data]
        if {$id ne "" && $id ne $::qc::lang} {setLang $id}
        setContent $data
        set ::qc::TB($e,sig) [fileSig $f]
        gitRefresh $e
    }
    floatTitle $e
    drawTabs
    return $e
}

# Tira o editor da prévia: a aba emprestada (ou a da prévia, se foi
# alterada) volta para a barra; a da prévia sem alterações fecha.
proc qc::ffPvRelease {} {
    variable FF
    variable TB
    set e [ffPvEd]
    if {$e eq ""} {return}
    set wasEd [expr {$e eq $::qc::ed}]
    if {$FF(pvOwn) && ![$e edit modified]} {
        set i [lsearch -exact $::qc::tabs $e]
        set ::qc::tabs [lreplace $::qc::tabs $i $i]
        edDrop $e
        destroy [winfo parent $e]
        catch {interp alias {} $e {}}
        array unset TB $e,*
    } else {
        if {$FF(pvOwn)} {
            set ::qc::status "[file tail $TB($e,file)]: alterações não salvas ficaram numa aba"
        }
        set n .pw.ed.t[incr ::qc::tabSeq]
        edCreate $n $e
        retarget $e $n
        edDrop $e
        destroy [winfo parent $e]
        catch {interp alias {} $e {}}
        # a aba emprestada era a exibida: volta a ser
        if {!$FF(pvOwn) && $FF(pvShown)} {
            activateTab $n 1
            set fl $FF(pvFiller)
            if {
                $fl ne "" && [winfo exists $fl] && ![$fl edit modified]
                && [$fl compare end-1c == 1.0]
            } {
                closeTab $fl
            }
        }
    }
    set FF(pvOwn) 0
    set FF(pvShown) 0
    set FF(pvFiller) ""
    if {$wasEd || $::qc::ed eq ""} {activateTab $::qc::dockCur 1}
    drawTabs
}

proc qc::ffClose {} {
    if {![winfo exists .ff]} {return}
    after cancel $::qc::FF(pvAfter)
    set act [expr {[ffPvEd] eq $::qc::ed}]
    ffPvRelease
    destroy .ff
    if {$act && [winfo exists $::qc::ed]} {activateTab $::qc::ed}
}

proc qc::ffApply {} {
    variable FF
    set top .ff
    if {!$FF(replace) || [$top.act.ok instate disabled]} {return}
    set srcs {}
    set n 0
    foreach s $FF(src) {
        lassign $s f w data occ
        set lines [split $data \n]
        set reps {}
        foreach o $occ {
            lassign $o l c len on
            if {!$on} {continue}
            set m [string range [lindex $lines $l-1] $c [expr {$c + $len - 1}]]
            set new [ffRepFor $m]
            if {[string first \n $new] >= 0} {continue}
            lappend reps [list $l $c $len $new]
        }
        if {[llength $reps]} {
            lappend srcs [list $f $w $data $reps]
            incr n [llength $reps]
        }
    }
    if {!$n} {return}
    set ok [tk_messageBox -parent $top -icon question -type yesno -title "Substituir" \
        -message "Substituir $n ocorrência(s) em [llength $srcs] arquivo(s)?" \
        -detail "Abas abertas mudam sem salvar; os demais arquivos são gravados.\
            Editar > Desfazer em arquivos volta tudo."]
    if {$ok ne "yes"} {return}
    set lb "\"[string range $FF(pat) 0 20]\" → \"[string range $FF(rep) 0 20]\""
    lassign [occApply $srcs $lb] nOcc nFile unsaved skipped
    set msg "Substituídas $nOcc ocorrência(s) em $nFile arquivo(s)"
    if {$unsaved} {append msg ", $unsaved aba(s) por salvar"}
    if {[llength $skipped]} {append msg "   —   não alterados (mudaram): [join $skipped {, }]"}
    set ::qc::status $msg
    ffRun
}

# ---------------------------------------------------------------------------

proc qc::addRecent {path} {
    variable cfg
    set l [lsearch -all -inline -not -exact $cfg(recent) $path]
    set cfg(recent) [lrange [linsert $l 0 $path] 0 9]
    updateRecentMenu
}

proc qc::addRecentDir {path} {
    variable cfg
    set l [lsearch -all -inline -not -exact $cfg(recentdirs) $path]
    set cfg(recentdirs) [lrange [linsert $l 0 $path] 0 9]
    updateRecentMenu
}

proc qc::updateRecentMenu {} {
    variable cfg
    foreach {m key cmd} {.mb.file.recent recent qc::openFile
                         .mb.file.recentdirs recentdirs qc::openFolder} {
        if {![winfo exists $m]} {continue}
        $m delete 0 end
        foreach p $cfg($key) {
            $m add command -label $p -command [list $cmd $p]
        }
        if {![llength $cfg($key)]} {
            $m add command -label "(vazio)" -state disabled
        } else {
            $m add separator
            $m add command -label "Limpar lista" \
                -command [list apply {k {set ::qc::cfg($k) {}; qc::updateRecentMenu}} $key]
        }
    }
}

proc qc::quit {{restart 0}} {
    variable TB
    variable cfg
    foreach w $::qc::tabs {
        if {[$w edit modified]} {
            activateTab $w
            if {![confirmDiscard]} {return}
        }
    }
    # a prévia da busca devolve a aba emprestada (ou fecha a dela)
    if {[winfo exists .ff]} {ffClose}
    # abas reabertas na próxima vez
    set cfg(tabs) {}
    foreach w $::qc::tabs {
        if {$TB($w,file) ne ""} {lappend cfg(tabs) $TB($w,file)}
    }
    set cfg(tabcur) $TB($::qc::ed,file)
    set pv [previewTab]
    set cfg(tabpv) [expr {$pv eq "" ? "" : $TB($pv,file)}]
    set cfg(floats) {}
    set cfg(split) {}
    foreach w $::qc::tabs {
        if {[winfo parent $w] eq ".pw.ed" || $TB($w,file) eq ""} {continue}
        if {[isSplit [winfo parent $w]]} {
            set cfg(split) [list $TB($w,file) [.pw.spl cget -orient]]
        } else {
            lappend cfg(floats) [list $TB($w,file) [wm geometry [winfo toplevel $w]]]
        }
    }
    stop
    termKill
    saveCfg
    catch {file delete -force [tmpDir]}
    if {$restart} {
        catch {exec [info nameofexecutable] $::qc::scriptPath &}
    }
    exit
}

# ---------------------------------------------------------------------------
# Console e execução
# ---------------------------------------------------------------------------

namespace eval qc {
    variable conGen 0      ;# conta as limpezas do console
    variable lintShown     ;# lintShown(<editor>) = conGen quando o linter
    array set lintShown {} ;# mostrou problemas dele no console
}

proc qc::conAppend {text tag} {
    variable con
    $con configure -state normal
    # linhas enormes (saída sem quebra de linha) deixam o widget text muito
    # lento: quebra a cada 2000 caracteres
    set col [lindex [split [$con index end-1c] .] 1]
    $con insert end [wrapLong $text $col 2000] $tag
    # limita o tamanho do console
    set lines [lindex [split [$con index end] .] 0]
    if {$lines > 50000} {$con delete 1.0 [expr {$lines - 40000}].0}
    $con configure -state disabled
    # rolar a cada pedaço é caro quando a saída é contínua: uma vez por ciclo
    variable conSee
    if {![info exists conSee]} {
        set conSee 1
        after idle {unset ::qc::conSee; $::qc::con see end}
    }
}

# Quebra os trechos de text que passariam de max caracteres numa linha
# (col = caracteres já presentes na linha corrente).
proc qc::wrapLong {text col max} {
    if {$col + [string length $text] <= $max} {return $text}
    set out ""
    foreach seg [split $text \n] {
        while {$col + [string length $seg] > $max} {
            set k [expr {max(0, $max - $col)}]
            append out [string range $seg 0 $k-1] \n
            set seg [string range $seg $k end]
            set col 0
        }
        append out $seg \n
        set col 0
    }
    return [string range $out 0 end-1]
}

proc qc::clearConsole {} {
    variable con
    variable conGen
    incr conGen
    $con configure -state normal
    $con delete 1.0 end
    $con configure -state disabled
}

proc qc::setRunning {on} {
    # terminal no lugar da saída: volta para a saída ao executar
    if {$on && $::qc::cfg(terminal) && $::qc::cfg(termpos) eq "replace"} {showTerminal 0}
    set s [expr {$on ? "disabled" : "!disabled"}]
    set ns [expr {$on ? "!disabled" : "disabled"}]
    .tb.run state $s
    .tb.stop state $ns
    .mb.script entryconfigure 0 -state [expr {$on ? "disabled" : "normal"}]
    .mb.script entryconfigure 1 -state [expr {$on ? "disabled" : "normal"}]
    .mb.script entryconfigure 2 -state [expr {$on ? "normal" : "disabled"}]
}

# Nome do arquivo temporário (o do arquivo atual ou script.<ext>) e código
# a executar, com o hook prepare da linguagem. Retorna dict name code mode.
proc qc::prepareCode {code selOnly} {
    variable file
    set exts [lget ext]
    set ext [string tolower [file extension $file]]
    set name [expr {$file ne "" && $ext in $exts ? [file tail $file] : "script[lindex $exts 0]"}]
    set mode ""
    set h [hook prepare]
    if {$h ne ""} {
        set p [$h $code $selOnly $file $name]
        if {[dict exists $p name]} {set name [dict get $p name]}
        if {[dict exists $p code]} {set code [dict get $p code]}
        if {[dict exists $p mode]} {set mode [dict get $p mode]}
    }
    return [dict create name $name code $code mode $mode]
}

# errPatterns (%F = arquivo) -> lista regex nº-de-grupos para o linkify.
proc qc::errPats {patterns name} {
    set pats {}
    set fre "(?:\[^\\s:(\"'\]*\[/\\\\\])?[reQuote $name]"
    foreach p $patterns {
        set p [string map [list %F $fre] $p]
        if {![catch {regexp -about -- $p} ab]} {lappend pats $p [lindex $ab 0]}
    }
    return $pats
}

# Os mesmos padrões para referências a outros arquivos (ex.: erro num módulo
# importado): %F vira um grupo que captura um caminho com extensão da
# linguagem. -> lista regex nº-de-grupos índice-do-grupo-do-arquivo.
proc qc::errPatsOther {patterns exts} {
    set ex {}
    foreach e $exts {lappend ex [reQuote [string trimleft $e .]]}
    if {![llength $ex]} {return {}}
    set fre "((?:\[A-Za-z\]:)?\[^\\s:\"'()<>\]*\[^\\s:\"'()<>/\\\\\]\\.(?:[join $ex |]))"
    set pats {}
    foreach p $patterns {
        set k [string first %F $p]
        if {$k < 0} {continue}
        set fi [reGroups [string range $p 0 $k-1]]
        set p [string map [list %F $fre] $p]
        if {![catch {regexp -about -- $p} ab]} {lappend pats $p [lindex $ab 0] $fi}
    }
    return $pats
}

# Número de grupos de captura abertos no trecho de regex s.
proc qc::reGroups {s} {
    set n 0
    set br 0
    set len [string length $s]
    for {set i 0} {$i < $len} {incr i} {
        set c [string index $s $i]
        if {$c eq "\\"} {incr i; continue}
        if {$br} {
            if {$c eq "\]"} {set br 0}
        } elseif {$c eq "\["} {
            set br 1
            if {[string index $s $i+1] eq "^"} {incr i}
            if {[string index $s $i+1] eq "\]"} {incr i}
        } elseif {$c eq "(" && [string index $s $i+1] ne "?"} {
            incr n
        }
    }
    return $n
}

# Caminho de uma referência a outro arquivo na saída (relativo à pasta da
# execução ou à pasta aberta no painel), ou "" se não existir.
proc qc::refPath {path wd} {
    set cands [list $path]
    if {[file pathtype $path] ne "absolute"} {
        set cands {}
        foreach d [list $wd $::qc::cfg(folder)] {
            if {$d ne ""} {lappend cands [file join $d $path]}
        }
    }
    foreach c $cands {
        if {[file isfile $c]} {
            set c [file normalize $c]
            if {[string first [file normalize [tmpDir]]/ $c] == 0} {return ""}
            return $c
        }
    }
    return ""
}

proc qc::run {selOnly} {
    variable ed
    variable R
    variable cfg
    variable file
    variable lang
    # linguagens sem execução própria (ex.: Markdown: pré-visualizar)
    set h [hook run]
    if {$h ne ""} {
        $h $selOnly
        return
    }
    if {[info exists R(fd)]} {
        set ::qc::status "Já existe uma execução em andamento (Ctrl+Break para interromper)"
        return
    }
    if {$cfg(saverun) && ![saveAll 0]} {return}
    set lineoff 0
    if {$selOnly} {
        if {![llength [$ed tag ranges sel]]} {
            set ::qc::status "Nenhum texto selecionado"
            return
        }
        set code [$ed get sel.first sel.last]
        set lineoff [expr {[lindex [split [$ed index sel.first] .] 0] - 1}]
    } else {
        set code [$ed get 1.0 end-1c]
    }
    if {$cfg(autoclear)} {clearConsole}
    set rn [currentRunner]
    if {$rn eq ""} {
        conAppend "[lget name]: nenhum interpretador definido.\n" stderr
        return
    }
    set exe [findExe $rn]
    if {$exe eq ""} {
        conAppend "[runnerLabel $rn] não encontrado (procurados: [runnerSearched $rn]).\n" stderr
        conAppend "Indique o executável em Executar > Opções de execução (Ctrl+E).\n" stderr
        return
    }
    ::qc::_edw tag remove errline 1.0 end
    ::qc::_edw tag remove warnline 1.0 end
    qc::clearLineMsgs

    set p [prepareCode $code $selOnly]
    set name [dict get $p name]
    set code [dict get $p code]
    set mode [dict get $p mode]
    set disp [expr {$file eq "" ? $name : [file tail $file]}]

    set dir [tmpDir]
    set script [file join $dir $name]
    if {$code ne "" && [string index $code end] ne "\n"} {append code \n}
    writeFile $script $code
    set wrapper ""
    if {[dict exists $rn wrapper]} {
        set wext [expr {[dict exists $rn wrapperExt] ? [dict get $rn wrapperExt] : ""}]
        set wrapper [file join $dir qconsole-wrapper$wext]
        writeFile $wrapper [dict get $rn wrapper]
    }
    set wd [expr {$file eq "" ? [pwd] : [file dirname $file]}]

    set opts [splitArgs [lcfg opts]]
    set pargs [splitArgs [lcfg args]]
    set cmd $exe
    foreach a [dict get $rn args] {
        switch -- $a {
            %F {lappend cmd $script}
            %W {lappend cmd $wrapper}
            %O {lappend cmd {*}$opts}
            %A {lappend cmd {*}$pargs}
            %--A {if {[llength $pargs]} {lappend cmd -- {*}$pargs}}
            default {lappend cmd $a}
        }
    }
    set h [hook command]
    if {$h ne ""} {
        set cmd [$h [expr {$selOnly ? "runsel" : "run"}] $rn $cmd $script $wd]
    }

    lassign [chan pipe] er ew
    set old [pwd]
    catch {cd $wd}
    set rc [withEnv $wd {catch {open |[list {*}$cmd 2>@ $ew] r+} fd}]
    cd $old
    if {$rc} {
        close $er; close $ew
        conAppend "Erro ao iniciar [runnerLabel $rn]: $fd\n" stderr
        return
    }
    close $ew
    catch {chan close $fd write}
    foreach c [list $fd $er] {
        fconfigure $c -blocking 0 -buffering none -translation auto
        setEncoding $c
    }
    # parâmetros de saída da linguagem/runner (o runner pode sobrepor)
    set d [dict merge [ldict] $rn]
    set pats [errPats [dict get $d errPatterns] $name]
    set opats [errPatsOther [dict get $d errPatterns] [lget ext]]
    set nlines [llength [split [string trimright $code \n] \n]]
    array set R [list fd $fd er $er open 2 t0 [clock milliseconds] lang $lang \
        opats $opats wd $wd \
        lineoff $lineoff script $script name $name disp $disp nlines $nlines \
        pats $pats col0 [dict get $d col0] infoRe [dict get $d infoRe] \
        warnRe [dict get $d warnRe] grayInfo [dict get $d grayInfo] \
        killed 0 pend "" sgr {} pid [lindex [pid $fd] 0] proj "" \
        ed $ed]
    chan event $fd readable [list qc::onStdout $fd]
    chan event $er readable [list qc::onStderr $er]

    set what [expr {$selOnly ? "seleção de $disp (a partir da linha [expr {$lineoff + 1}])" : $disp}]
    set info [list $what [runnerLabel $rn]]
    if {$mode ne ""} {lappend info $mode}
    lappend info [clock format [clock seconds] -format %H:%M:%S]
    conAppend "▶ [join $info {  ·  }]\n" info
    setRunning 1
    set ::qc::status "Executando…"
}

proc qc::onStdout {fd} {
    # em blocos: com saída contínua a interface continua respondendo
    set data [read $fd 65536]
    if {$data ne ""} {
        conAnsi $data stdout
        if {$::qc::R(proj) ne ""} {projScan}
    }
    if {[eof $fd]} {
        chan event $fd readable {}
        streamClosed
    }
}

# Texto com sequências ANSI SGR (cores/negrito) -> tags do console.
proc qc::conAnsi {data base} {
    variable R
    set data $R(pend)$data
    set R(pend) ""
    # sequência incompleta no fim do bloco: guarda para o próximo
    if {[regexp -indices {\x1b(?:\[[0-9;?]*)?$} $data m]} {
        set R(pend) [string range $data [lindex $m 0] end]
        set data [string range $data 0 [lindex $m 0]-1]
    }
    set pos 0
    foreach {m p f} [regexp -all -inline -indices {\x1b\[([0-9;?]*)([A-Za-z])} $data] {
        if {[lindex $m 0] > $pos} {
            conAppend [string range $data $pos [lindex $m 0]-1] [list $base {*}$R(sgr)]
        }
        set pos [expr {[lindex $m 1] + 1}]
        if {[string range $data {*}$f] ne "m"} {continue}
        foreach c [split [string range $data {*}$p] ";"] {
            if {$c ne "" && ![string is integer -strict $c]} {continue}
            if {$c eq "" || $c == 0} {
                set R(sgr) {}
            } elseif {$c == 1} {
                lappend R(sgr) ansiB
            } elseif {$c == 22} {
                set R(sgr) [lsearch -all -inline -not -exact $R(sgr) ansiB]
            } elseif {($c >= 30 && $c <= 37) || ($c >= 90 && $c <= 97) || $c == 39} {
                set R(sgr) [lsearch -all -inline -not -glob $R(sgr) {ansi[0-9]*}]
                if {$c != 39} {lappend R(sgr) ansi$c}
            }
        }
    }
    if {$pos < [string length $data]} {
        conAppend [string range $data $pos end] [list $base {*}$R(sgr)]
    }
}

proc qc::onStderr {er} {
    # com tempo limitado: um programa que escreve sem parar no stderr
    # (ex.: recursão infinita com mensagens) não pode prender a interface
    # neste laço; o que sobrar no canal dispara o evento de novo
    set t0 [clock milliseconds]
    while {[clock milliseconds] - $t0 < 30 && [gets $er line] >= 0} {
        if {$::qc::R(proj) ne ""} {
            conAnsi $line\n stderr
            projScan
        } else {
            errLine $line
        }
    }
    if {[eof $er]} {
        chan event $er readable {}
        streamClosed
    }
}

# Uma linha do stderr: hook stderrLine da linguagem (que devolve pares
# tag/texto, ou "-" para o tratamento padrão) ou classificação por regex.
proc qc::errLine {raw} {
    variable R
    set h [hook stderrLine $R(lang)]
    if {$h ne ""} {
        set res [$h $raw]
        if {$res ne "-"} {
            foreach {tag text} $res {linkify $text $tag}
            return
        }
    }
    # barras de progresso: fica só com o último trecho após \r
    set k [string last \r $raw]
    if {$k >= 0} {set raw [string range $raw $k+1 end]}
    set gray [string match "*\x1b\\\[90m*" $raw]
    set line [string map [list [tmpDir]/ ""] [stripAnsi $raw]]
    if {$R(warnRe) ne "" && [regexp -- $R(warnRe) $line]} {
        set tag warn
    } elseif {($R(grayInfo) && $gray) || ($R(infoRe) ne "" && [regexp -- $R(infoRe) $line])} {
        set tag info
    } else {
        set tag stderr
    }
    linkify $line $tag
}

# Troca referências ao arquivo temporário (padrões errPatterns da linguagem)
# por links clicáveis para a linha correspondente no editor.
# ctx: array com o estado (o da execução, ou o da verificação/formatação).
# Retorna o número de referências encontradas.
proc qc::linkify {line tag {ctx ::qc::R}} {
    upvar #0 $ctx R
    variable con
    variable linkSeq
    set hits {}
    foreach {pat ng} $R(pats) {
        set m [regexp -all -inline -indices -- $pat $line]
        set step [expr {$ng + 1}]
        for {set i 0} {$i < [llength $m]} {incr i $step} {
            set whole [lindex $m $i]
            set lg [expr {$ng >= 1 ? [lindex $m $i+1] : {-1 -1}}]
            set cg [expr {$ng >= 2 ? [lindex $m $i+2] : {-1 -1}}]
            if {[lindex $lg 0] >= 0} {lappend hits [list {*}$whole {*}$lg {*}$cg ""]}
        }
    }
    # referências a outros arquivos (depois: o arquivo atual tem prioridade)
    if {[info exists R(opats)]} {
        foreach {pat ng fi} $R(opats) {
            set m [regexp -all -inline -indices -- $pat $line]
            set step [expr {$ng + 1}]
            for {set i 0} {$i < [llength $m]} {incr i $step} {
                set g [lrange $m $i+1 $i+$ng]
                set fg [lindex $g $fi]
                set g [lreplace $g $fi $fi]
                lassign [concat $g {{-1 -1} {-1 -1}}] lg cg
                if {[lindex $lg 0] < 0} {continue}
                set path [refPath [string range $line {*}$fg] $R(wd)]
                if {$path eq "" || $path eq $::qc::file} {continue}
                lappend hits [list {*}[lindex $m $i] {*}$lg {*}$cg $path]
            }
        }
    }
    set pos 0
    set nlinks 0
    foreach h [lsort -integer -index 0 $hits] {
        lassign $h ms me ls le cs ce path
        if {$ms < $pos} {continue}
        if {$path ne ""} {
            set col 0
            if {$cs >= 0} {
                set col [string range $line $cs $ce]
                if {!$R(col0)} {incr col -1}
                if {$col < 0} {set col 0}
            }
            conAppend [string range $line $pos $ms-1] $tag
            set lt link[incr linkSeq]
            incr nlinks
            conAppend [string range $line $ms $me] [list $tag link $lt]
            $con tag bind $lt <1> [list qc::openAt $path [string range $line $ls $le] $col]
            set pos [expr {$me + 1}]
            continue
        }
        set n [string range $line $ls $le]
        # linhas além do fim são de código gerado pelo interpretador/wrapper
        # (a linha seguinte à última é aceita: "fim inesperado do arquivo")
        if {$n < 1 || $n > $R(nlines) + 1} {continue}
        set target [expr {min($n, max($R(nlines), 1)) + $R(lineoff)}]
        set col 0
        if {$cs >= 0} {
            set col [string range $line $cs $ce]
            if {!$R(col0)} {incr col -1}
            if {$col < 0} {set col 0}
        }
        # troca o caminho do temporário pelo nome exibido e a linha pela real
        set segs [list [list $ls $le $target]]
        set k [string first $R(name) [string range $line $ms $me]]
        if {$k >= 0} {
            set ps [expr {$ms + $k}]
            set pe [expr {$ps + [string length $R(name)] - 1}]
            while {$ps > $ms && [string index $line $ps-1] ni {" " "\t" : ( \" '}} {incr ps -1}
            lappend segs [list $ps $pe $R(disp)]
        }
        set txt ""
        set p $ms
        foreach s [lsort -integer -index 0 $segs] {
            lassign $s a z rep
            append txt [string range $line $p $a-1] $rep
            set p [expr {$z + 1}]
        }
        append txt [string range $line $p $me]
        conAppend [string range $line $pos $ms-1] $tag
        set lt link[incr linkSeq]
        incr nlinks
        conAppend $txt [list $tag link $lt]
        $con tag bind $lt <1> [list qc::gotoTabLine $R(ed) $target $col]
        set pos [expr {$me + 1}]
        if {$tag in {warn stderr} && [winfo exists $R(ed)]} {
            set lt [expr {$tag eq "warn" ? "warnline" : "errline"}]
            $R(ed) tag add $lt $target.0 "$target.0 lineend +1c"
            addLineMsg $R(ed) $target $tag [string range $line $me+1 end] $line
        }
    }
    conAppend [string range $line $pos end]\n $tag
    return $nlinks
}

# --- mensagens das linhas marcadas (errline/warnline) -----------------------
# Cada mensagem fica numa tag lmsg<n> sobre a linha (acompanha as edições);
# o texto vai em LMSG(lmsg<n>) = {tag mensagem}. A dica do mouse mostra as
# mensagens da linha enquanto ela continuar marcada.

proc qc::addLineMsg {ed line tag rest whole} {
    variable LMSG
    variable lmsgSeq
    set msg [string trim $rest " \t:-"]
    if {$msg eq ""} {set msg [string trim $whole]}
    set mt lmsg[incr lmsgSeq]
    set LMSG($mt) [list $tag $msg]
    $ed tag add $mt $line.0 "$line.0 lineend"
    $ed tag lower $mt
}

# Apaga as mensagens do editor w (padrão: a aba ativa); as marcas são
# removidas à parte.
proc qc::clearLineMsgs {{w ""}} {
    variable LMSG
    if {![array size LMSG]} {return}
    if {$w eq ""} {set w $::qc::ed}
    if {![winfo exists $w]} {return}
    foreach mt [lsearch -all -inline -glob [$w tag names] lmsg*] {
        $w tag delete $mt
        unset -nocomplain LMSG($mt)
    }
}

# Mensagens {tag texto} da linha do índice i, se ela ainda estiver marcada.
proc qc::lineMsgsAt {w i} {
    variable LMSG
    set a [$w index "$i linestart"]
    set names [$w tag names $a]
    if {"errline" ni $names && "warnline" ni $names} {return {}}
    set out {}
    foreach mt [lsort -dictionary [lsearch -all -inline -glob $names lmsg*]] {
        if {[info exists LMSG($mt)] && $LMSG($mt) ni $out} {lappend out $LMSG($mt)}
    }
    return $out
}

proc qc::tipShowMsgs {w key msgs x a} {
    variable C
    variable tipKey
    if {$w ne $::qc::ed || ![winfo exists $w]} {return}
    catch {destroy .tip}
    set tipKey $key
    set t .tip
    toplevel $t -background #555555
    wm withdraw $t
    wm overrideredirect $t 1
    catch {wm attributes $t -type tooltip}
    text $t.t -background $C(ui) -foreground $C(edfg) -font QcMono -bd 0 \
        -highlightthickness 0 -padx 8 -pady 6 -wrap word -cursor arrow
    pack $t.t -padx 1 -pady 1
    $t.t tag configure warn -foreground #e0c46c
    $t.t tag configure stderr -foreground #ff8a80
    foreach m [lrange $msgs 0 9] {
        lassign $m tag msg
        # mensagens com a forma inteira (ex.: "bad let in form (define ...)")
        if {[string length $msg] > 400} {set msg "[string range $msg 0 398]…"}
        $t.t insert end [expr {$tag eq "warn" ? "⚠ " : "✖ "}] $tag "$msg\n"
    }
    if {[llength $msgs] > 10} {$t.t insert end "+[expr {[llength $msgs] - 10}] outras\n"}
    $t.t delete end-1c
    set wmax 10
    foreach ln [split [$t.t get 1.0 end-1c] \n] {
        set wmax [expr {max($wmax, min(100, [string length $ln]))}]
    }
    # linhas com a quebra por palavras: contadas aqui, porque o "count
    # -displaylines" da janela ainda não exibida usa largura de 1 pixel (uma
    # linha por letra: dica enorme e vazia)
    set nl 0
    foreach ln [split [$t.t get 1.0 end-1c] \n] {incr nl [wrapCount $ln $wmax]}
    $t.t configure -width $wmax -height $nl -state disabled
    tipPlace $w $t $x $a
}

# Número de linhas de text quebrado por palavras em width colunas (como o
# -wrap word do widget text).
proc qc::wrapCount {text width} {
    set n 1
    set col 0
    foreach wd [split $text " "] {
        set len [string length $wd]
        if {$col > 0 && $col + 1 + $len > $width} {
            incr n
            set col 0
        }
        set col [expr {$col == 0 ? $len : $col + 1 + $len}]
        while {$col > $width} {
            incr n
            incr col -$width
        }
    }
    return $n
}

proc qc::streamClosed {} {
    variable R
    if {[incr R(open) -1] > 0} {return}
    set fd $R(fd)
    fconfigure $fd -blocking 1
    set code 0
    if {[catch {close $fd} msg opts]} {
        set ec [dict get $opts -errorcode]
        switch -- [lindex $ec 0] {
            CHILDSTATUS {set code [lindex $ec 2]}
            CHILDKILLED {set code [lindex $ec 2]}
            default {set code "?"}
        }
    }
    catch {close $R(er)}
    if {$R(proj) ne ""} {
        if {[$::qc::con get end-2c] ne "\n"} {conAppend \n stdout}
        projScan
    }
    set secs [expr {([clock milliseconds] - $R(t0)) / 1000.0}]
    if {$R(killed)} {
        conAppend "■ Interrompido após [format %.3f $secs] s\n" stderr
        set ::qc::status "Interrompido"
    } else {
        set tag [expr {$code eq "0" ? "info" : "stderr"}]
        conAppend "■ Finalizado em [format %.3f $secs] s (código de saída $code)\n" $tag
        set ::qc::status "Finalizado em [format %.3f $secs] s"
    }
    array unset R
    setRunning 0
}

# Processos filhos (launchers como o do scala disparam outros processos).
proc qc::descendants {pid} {
    set out {}
    if {![catch {exec pgrep -P $pid} kids]} {
        foreach k $kids {lappend out $k {*}[descendants $k]}
    }
    return $out
}

proc qc::stop {} {
    variable R
    if {![info exists R(pid)]} {return}
    set R(killed) 1
    if {$::tcl_platform(platform) eq "windows"} {
        catch {exec {*}[auto_execok taskkill] /F /T /PID $R(pid)}
        return
    }
    set all [linsert [descendants $R(pid)] 0 $R(pid)]
    catch {exec kill {*}$all}
    # processos que demoram a sair (ex.: JVM): força após 3 s
    # tclint-disable-next-line command-args
    after 3000 [list apply {{all t0} {
        if {[info exists ::qc::R(t0)] && $::qc::R(t0) == $t0} {
            catch {exec kill -9 {*}$all}
        }
    }} $all $R(t0)]
}

# ---------------------------------------------------------------------------
# Verificação (linter) e formatação
# ---------------------------------------------------------------------------
# Chaves "linters" e "formatters" da linguagem: listas de dicionários
#   name label exe args       como nos runners; nos args: %F arquivo,
#                             %C opção de configuração, %O opções do runner,
#                             %S script auxiliar, %D pasta temporária,
#                             %R pasta do arquivo, %N caminho do arquivo
#                             original (ou <pasta>/<nome> se não salvo)
#   runner                    só vale com esse runner (ex.: guile, chez)
#   useRunner 1               usa o executável do runner corrente
#   nearRunner 1              procura exe primeiro na pasta do executável
#                             do runner (ex.: switch do opam), depois no PATH
#   script scriptExt          script auxiliar gravado na pasta temporária
#   config configArg          arquivos de configuração procurados da pasta
#                             do arquivo para cima; configArg com %P = caminho
#   configDefault             arquivo da pasta lang/ usado quando nenhum
#                             desses existe
#   noConfigArg               %C quando nenhum desses arquivos existe
#   optsKeep                  só estas opções do runner vão para %O
#                             (opção -> nº de valores)
#   output stdout|inplace     (formatador) resultado na saída ou no arquivo
#   doneRe failRe             (formatador) saída com código diferente de 0 que
#                             ainda é sucesso: casa com doneRe e não com
#                             failRe (ex.: sobraram avisos de estilo)
#   fixIndent 1               (formatador) refaz o recuo do resultado (a
#                             ferramenta erra, ex.: "}" depois de um ''')
#   errPatterns col0          como na linguagem (padrão: os dela)
#   warnRe errRe infoRe       classificação das linhas (aviso/erro/info);
#   tag                       linhas não classificadas: herdam a anterior,
#                             começando por "tag" (padrão stderr)
#   groupRe                   linha que inicia uma mensagem: todas as linhas
#                             dela recebem a classificação achada nela
#                             (quando o "Warning"/"Error" vem depois do local)
#   ignoreRe                  linhas descartadas
# Sem formatador externo, o hook "reformat" da linguagem (texto -> texto).

# Ferramenta corrente do tipo kind (linters/formatters): a primeira instalada
# ou, se nenhuma estiver, a primeira; "" se não houver.
proc qc::currentTool {kind} {
    set rn [currentRunner]
    set rname [expr {$rn eq "" ? "" : [dict get $rn name]}]
    set first ""
    foreach t [lget $kind] {
        if {[dict exists $t runner] && [dict get $t runner] ne $rname} {continue}
        if {[toolExe $t] ne ""} {return $t}
        if {$first eq ""} {set first $t}
    }
    return $first
}

# Ferramenta externa a usar: a corrente ou, se ela não estiver instalada e
# a linguagem tiver uma embutida (hook reformat/lint), "" (usa a embutida).
proc qc::extTool {kind} {
    set t [currentTool $kind]
    if {$t ne "" && [toolExe $t] eq ""} {
        set h [hook [expr {$kind eq "formatters" ? "reformat" : "lint"}]]
        if {$h ne ""} {return ""}
    }
    return $t
}

proc qc::toolGet {t key {def ""}} {
    return [expr {[dict exists $t $key] ? [dict get $t $key] : $def}]
}

# Executável: opção exe.<nome> da configuração, o do runner (useRunner) ou
# busca no PATH.
proc qc::toolExe {t} {
    set user [lcfg exe.[dict get $t name]]
    if {$user ne ""} {return [list $user]}
    if {[toolGet $t useRunner 0]} {
        set rn [currentRunner]
        return [expr {$rn eq "" ? "" : [findExe $rn]}]
    }
    if {[toolGet $t nearRunner 0]} {
        set rn [currentRunner]
        set rexe [expr {$rn eq "" ? "" : [lindex [findExe $rn] 0]}]
        if {$rexe ne "" && [file pathtype $rexe] ne "relative"} {
            set dir [file dirname $rexe]
            foreach n [toolGet $t exe] {
                foreach c [list [file join $dir $n] [file join $dir $n.exe]] {
                    if {[file isfile $c] && [file executable $c]} {return [list $c]}
                }
            }
        }
    }
    foreach n [toolGet $t exe] {
        set p [auto_execok $n]
        if {$p ne ""} {return $p}
    }
    return ""
}

proc qc::toolMissing {t} {
    if {[toolGet $t useRunner 0]} {
        set rn [currentRunner]
        set what [expr {$rn eq "" ? "" : " (procurados: [runnerSearched $rn])"}]
    } else {
        set what " (procurados: [join [toolGet $t exe] {, }])"
    }
    conAppend "[runnerLabel $t] não encontrado$what.\n" stderr
    set ::qc::status "[runnerLabel $t] não encontrado"
}

# Primeiro dos arquivos names achado de dir para cima, ou "".
proc qc::findUp {dir names} {
    set dir [file normalize $dir]
    while 1 {
        foreach n $names {
            set p [file join $dir $n]
            if {[file isfile $p]} {return $p}
        }
        set up [file dirname $dir]
        if {$up eq $dir} {return ""}
        set dir $up
    }
}

# Linha de comando da ferramenta para o arquivo path (wd = pasta do original).
proc qc::toolCmd {t exe path wd} {
    set dir [file dirname $path]
    set orig [expr {$::qc::file ne "" ? $::qc::file : [file join $wd [file tail $path]]}]
    set map [list %D $dir %R $wd %N $orig]
    set conf [findUp $wd [toolGet $t config]]
    if {$conf eq "" && [toolGet $t configDefault] ne ""} {
        set conf [file join [file dirname $::qc::scriptPath] lang [toolGet $t configDefault]]
        if {![file isfile $conf]} {set conf ""}
    }
    if {$conf ne ""} {
        set cargs [lmap a [toolGet $t configArg] {string map [list %P $conf {*}$map] $a}]
    } else {
        set cargs [lmap a [toolGet $t noConfigArg] {string map $map $a}]
    }
    set script ""
    if {[dict exists $t script]} {
        set script [file join $dir qconsole-[dict get $t name][toolGet $t scriptExt]]
        writeFile $script [dict get $t script]
    }
    set opts [splitArgs [lcfg opts]]
    if {[dict exists $t optsKeep]} {
        set keep [dict get $t optsKeep]
        set o {}
        for {set i 0} {$i < [llength $opts]} {incr i} {
            set a [lindex $opts $i]
            if {[dict exists $keep $a]} {
                set n [dict get $keep $a]
                lappend o {*}[lrange $opts $i [expr {$i + $n}]]
                incr i $n
            }
        }
        set opts $o
    }
    set cmd $exe
    foreach a [dict get $t args] {
        switch -- $a {
            %F {lappend cmd $path}
            %C {lappend cmd {*}$cargs}
            %O {lappend cmd {*}$opts}
            %S {lappend cmd $script}
            default {lappend cmd [string map $map $a]}
        }
    }
    # hook command: ajusta a linha de comando (ex.: overlay do Go)
    set h [hook command]
    if {$h ne ""} {set cmd [$h tool $t $cmd $path $wd]}
    return $cmd
}

# Grava o texto do editor em <tmp>/<sub>/<nome> e prepara o array ctx (o
# estado usado pelo linkify). Retorna o caminho gravado.
proc qc::toolSetup {ctx sub t code} {
    upvar #0 $ctx X
    variable file
    variable ed
    set name [dict get [prepareCode $code 0] name]
    set dir [file join [tmpDir] $sub]
    file mkdir $dir
    set path [file join $dir $name]
    if {$code ne "" && [string index $code end] ne "\n"} {append code \n}
    writeFile $path $code
    set pats [errPats [toolGet $t errPatterns [lget errPatterns]] $name]
    set opats [errPatsOther [toolGet $t errPatterns [lget errPatterns]] [lget ext]]
    array unset X
    array set X [list ed $ed tool $t name $name dir $dir code $code lineoff 0 \
        opats $opats wd [expr {$file eq "" ? [pwd] : [file dirname $file]}] \
        disp [expr {$file eq "" ? $name : [file tail $file]}] \
        nlines [llength [split [string trimright $code \n] \n]] \
        pats $pats col0 [toolGet $t col0 [lget col0]] \
        t0 [clock milliseconds]]
    return $path
}

# Executa cmd em segundo plano (stdout e stderr separados) e, ao terminar,
# chama {*}$done código stdout stderr.
proc qc::toolExec {cmd wd done} {
    variable TX
    lassign [chan pipe] er ew
    set old [pwd]
    catch {cd $wd}
    set rc [withEnv $wd {catch {open |[list {*}$cmd 2>@ $ew] r+} fd}]
    cd $old
    close $ew
    if {$rc} {
        close $er
        {*}$done -1 "" $fd
        return
    }
    catch {chan close $fd write}
    foreach c [list $fd $er] {
        fconfigure $c -blocking 0 -translation auto
        setEncoding $c
    }
    set id [incr ::qc::toolSeq]
    set TX($id) [dict create out "" err "" open 2 fd $fd er $er done $done]
    chan event $fd readable [list qc::toolRead $id $fd out]
    chan event $er readable [list qc::toolRead $id $er err]
}

proc qc::toolRead {id ch key} {
    variable TX
    dict append TX($id) $key [read $ch]
    if {![eof $ch]} {return}
    chan event $ch readable {}
    dict incr TX($id) open -1
    if {[dict get $TX($id) open] > 0} {return}
    set t $TX($id)
    unset TX($id)
    set fd [dict get $t fd]
    fconfigure $fd -blocking 1
    set code 0
    if {[catch {close $fd} msg opts]} {
        set ec [dict get $opts -errorcode]
        set code [expr {[lindex $ec 0] in {CHILDSTATUS CHILDKILLED} ? [lindex $ec 2] : "?"}]
    }
    catch {close [dict get $t er]}
    {*}[dict get $t done] $code [dict get $t out] [dict get $t err]
}

# Saída da ferramenta no console, com links para as linhas citadas.
# Retorna o número de referências (problemas) encontradas.
proc qc::toolOutput {ctx out err} {
    upvar #0 $ctx X
    set t $X(tool)
    set warnRe [toolGet $t warnRe]
    set errRe [toolGet $t errRe]
    set infoRe [toolGet $t infoRe]
    set ignoreRe [toolGet $t ignoreRe]
    set groupRe [toolGet $t groupRe]
    set cur [toolGet $t tag stderr]
    set n 0
    set lines {}
    foreach raw [concat [split [string trimright $out] \n] [split [string trimright $err] \n]] {
        set k [string last \r $raw]
        if {$k >= 0} {set raw [string range $raw $k+1 end]}
        set line [string map [list $X(dir)/ "" [tmpDir]/ ""] [stripAnsi $raw]]
        if {[string trim $line] eq ""} {continue}
        if {$ignoreRe ne "" && [regexp -- $ignoreRe $line]} {continue}
        lappend lines $line
    }
    if {$groupRe ne ""} {
        # mensagens em grupos: a classificação vale para o grupo inteiro
        set groups {}
        foreach line $lines {
            if {![llength $groups] || [regexp -- $groupRe $line]} {
                lappend groups [list $line]
            } else {
                lset groups end [list {*}[lindex $groups end] $line]
            }
        }
        foreach g $groups {
            set tag [toolGet $t tag stderr]
            foreach line $g {
                if {$warnRe ne "" && [regexp -- $warnRe $line]} {
                    set tag warn
                    break
                }
                if {$errRe ne "" && [regexp -- $errRe $line]} {
                    set tag stderr
                    break
                }
            }
            foreach line $g {incr n [linkify $line $tag $ctx]}
        }
        return $n
    }
    foreach line $lines {
        if {$warnRe ne "" && [regexp -- $warnRe $line]} {
            set tag [set cur warn]
        } elseif {$errRe ne "" && [regexp -- $errRe $line]} {
            set tag [set cur stderr]
        } elseif {$infoRe ne "" && [regexp -- $infoRe $line]} {
            set tag info
        } else {
            set tag $cur
        }
        incr n [linkify $line $tag $ctx]
    }
    return $n
}

proc qc::toolHeader {verb ctx} {
    upvar #0 $ctx X
    if {$::qc::cfg(autoclear) && ![info exists ::qc::R(fd)]} {clearConsole}
    set when [clock format [clock seconds] -format %H:%M:%S]
    conAppend "▶ $verb $X(disp)  ·  [runnerLabel $X(tool)]  ·  $when\n" info
}

proc qc::toolSecs {ctx} {
    upvar #0 $ctx X
    return [format %.3f [expr {([clock milliseconds] - $X(t0)) / 1000.0}]]
}

# --- verificação (linter) ---------------------------------------------------

# onSave: chamado por "Verificar ao salvar" (sem avisos se não houver
# verificador; a saída só vai para o console se houver o que mostrar).
proc qc::lint {{onSave 0}} {
    variable ed
    variable LT
    variable file
    if {[info exists LT(ed)]} {
        if {!$onSave} {set ::qc::status "Já existe uma verificação em andamento"}
        return
    }
    set t [extTool linters]
    if {$t eq "" && [hook lint] ne ""} {
        lintBuiltin $onSave
        return
    }
    if {$t eq ""} {
        if {!$onSave} {set ::qc::status "[lget name]: nenhum verificador (linter) disponível"}
        return
    }
    set exe [toolExe $t]
    if {$exe eq ""} {
        if {!$onSave} {toolMissing $t}
        return
    }
    set path [toolSetup ::qc::LT lint $t [$ed get 1.0 end-1c]]
    set LT(save) $onSave
    set LT(saved) $::qc::status
    set wd [expr {$file eq "" ? [pwd] : [file dirname $file]}]
    foreach tg {errline warnline} {$ed tag remove $tg 1.0 end}
    clearLineMsgs $ed
    if {!$onSave} {
        toolHeader Verificando ::qc::LT
        set ::qc::status "Verificando…"
    }
    toolExec [toolCmd $t $exe $path $wd] $wd qc::lintDone
}

# Verificador embutido (hook lint: texto -> lista {linha coluna mensagem
# aviso?}), com a mesma saída das ferramentas externas.
proc qc::lintBuiltin {onSave} {
    variable ed
    variable LT
    set t [dict create name builtin label "verificação embutida" args {} \
        errPatterns {{%F:([0-9]+):([0-9]+):}} warnRe {^\S+:[0-9]+:[0-9]+: aviso:}]
    set code [$ed get 1.0 end-1c]
    toolSetup ::qc::LT lint $t $code
    set LT(save) $onSave
    set LT(saved) $::qc::status
    foreach tg {errline warnline} {$ed tag remove $tg 1.0 end}
    clearLineMsgs $ed
    if {!$onSave} {toolHeader Verificando ::qc::LT}
    if {[catch {[hook lint] $code} probs]} {
        set probs [list [list 1 1 "erro interno: $probs"]]
    }
    set out {}
    set bad 0
    foreach p $probs {
        lassign $p l c msg warn
        if {$warn eq ""} {set warn 0}
        if {!$warn} {set bad 1}
        append out "$LT(name):$l:$c: [expr {$warn ? "aviso" : "erro"}]: $msg\n"
    }
    lintDone [expr {$bad ? 1 : 0}] $out ""
}

proc qc::lintDone {code out err} {
    variable LT
    # o texto mudou desde o início: as linhas citadas já não valem
    if {![winfo exists $LT(ed)]
        || [string trimright [$LT(ed) get 1.0 end-1c] \n] ne [string trimright $LT(code) \n]} {
        array unset LT
        return
    }
    # hook lintExtra: problemas a mais, verificados pelo tcode (ex.: número
    # de argumentos dos procedimentos dos records do Scheme)
    set extra {}
    set h [hook lintExtra]
    if {$h ne "" && [dict get $LT(tool) name] ne "builtin" && ![catch {$h $LT(code)} probs]} {
        foreach p $probs {
            lassign $p l c msg warn
            if {$warn eq ""} {set warn 0}
            lappend extra "$LT(name):$l:$c: [expr {$warn ? "aviso" : "erro"}]: $msg" \
                [expr {$warn ? "warn" : "stderr"}]
        }
    }
    set quiet [expr {$LT(save) && $code eq "0" && [string trim $out$err] eq "" && ![llength $extra]}]
    # problemas deste editor ainda no console (verificação anterior): a
    # verificação sem problemas aparece também, senão eles continuam lá como
    # se valessem
    variable lintShown
    variable conGen
    if {$quiet && !([info exists lintShown($LT(ed))] && $lintShown($LT(ed)) == $conGen)} {
        set ::qc::status "$LT(saved)  ·  nenhum problema ([runnerLabel $LT(tool)])"
        array unset LT
        return
    }
    unset -nocomplain lintShown($LT(ed))
    if {$LT(save)} {toolHeader Verificando ::qc::LT}
    set n [toolOutput ::qc::LT $out $err]
    if {[llength $extra]} {
        lappend LT(pats) {*}[errPats {{%F:([0-9]+):([0-9]+):}} $LT(name)]
        set LT(col0) 0
        foreach {line tag} $extra {incr n [linkify $line $tag ::qc::LT]}
    }
    set secs [toolSecs ::qc::LT]
    if {$n > 0} {
        set msg "$n problema(s) encontrado(s)"
        conAppend "■ $msg em $secs s\n" warn
    } elseif {$code eq "0"} {
        set msg "Nenhum problema encontrado"
        conAppend "■ $msg ($secs s)\n" info
    } else {
        set msg "[runnerLabel $LT(tool)] terminou com código de saída $code"
        conAppend "■ $msg\n" stderr
    }
    if {$n > 0} {
        append msg " (passe o mouse na linha marcada)"
        set lintShown($LT(ed)) $conGen
    }
    set ::qc::status [expr {$LT(save) ? "$LT(saved)  ·  $msg" : $msg}]
    array unset LT
}

# --- formatação -------------------------------------------------------------

# onSave: chamado por "Formatar ao salvar" (sem mensagens na saída; salva de
# novo ao terminar).
proc qc::formatCode {{onSave 0}} {
    variable ed
    variable FT
    variable file
    if {[info exists FT(ed)]} {
        if {!$onSave} {set ::qc::status "Já existe uma formatação em andamento"}
        return
    }
    set code [$ed get 1.0 end-1c]
    set t [extTool formatters]
    if {$t eq ""} {
        set h [hook reformat]
        if {$h eq ""} {
            set ::qc::status "[lget name]: nenhum formatador disponível"
            return
        }
        if {[catch {$h $code} new]} {
            set ::qc::status "Erro ao formatar: $new"
            return
        }
        applyFormatted $ed $code $new
        return
    }
    set exe [toolExe $t]
    if {$exe eq ""} {
        if {$onSave} {
            append ::qc::status "  ([runnerLabel $t] não encontrado: não formatado)"
        } else {
            toolMissing $t
        }
        return
    }
    set path [toolSetup ::qc::FT fmt $t $code]
    set FT(orig) $code
    set FT(path) $path
    set FT(save) $onSave
    set wd [expr {$file eq "" ? [pwd] : [file dirname $file]}]
    set ::qc::status "Formatando com [runnerLabel $t]…"
    set FT(t0) [clock milliseconds]
    # só aparece se demorar (formatadores rápidos não piscam)
    after 150 [list qc::fmtBusy $ed $FT(t0)]
    toolExec [toolCmd $t $exe $path $wd] $wd qc::formatDone
}

# Aviso animado no canto do editor enquanto a formatação t0 estiver em
# andamento; some sozinho quando ela termina, dê certo ou não.
proc qc::fmtBusy {ed t0 {i 0}} {
    variable FT
    variable C
    if {![winfo exists $ed]} {return}
    set b $ed.fmtbusy
    if {![info exists FT(t0)] || $FT(t0) != $t0} {
        # outra formatação já pode estar usando o aviso
        if {![info exists FT(ed)] || $FT(ed) ne $ed} {destroy $b}
        return
    }
    if {![winfo exists $b]} {
        label $b -background $C(accent) -foreground #ffffff -font TkDefaultFont \
            -padx 10 -pady 4 -bd 0 -cursor watch
        place $b -relx 1 -x -14 -y 10 -anchor ne
    }
    raise $b
    set secs [expr {([clock milliseconds] - $t0) / 1000}]
    $b configure -text "[lindex {◐ ◓ ◑ ◒} [expr {$i % 4}]]  Formatando…[expr {$secs ? " $secs s" : ""}]"
    after 150 [list qc::fmtBusy $ed $t0 [incr i]]
}

# Texto formatado pela ferramenta (com fixIndent 1, o recuo é refeito aqui).
proc qc::toolText {out} {
    variable FT
    return [expr {[toolGet $FT(tool) output stdout] eq "stdout" ? $out : [readFile $FT(path)]}]
}

proc qc::braceBalance {text} {
    return [expr {[string length [string map {\} ""} $text]] - [string length [string map {\{ ""} $text]]}]
}

proc qc::formatResult {out} {
    variable FT
    if {[info exists FT(alt)]} {return $FT(alt)}
    set new [toolText $out]
    if {[toolGet $FT(tool) fixIndent 0]} {
        catch {set new [bfAll [edLang $FT(ed)] $new]}
    }
    return $new
}

proc qc::formatDone {code out err} {
    variable FT
    set ed $FT(ed)
    set orig $FT(orig)
    set doneRe [toolGet $FT(tool) doneRe]
    if {$code eq "1" && $doneRe ne "" && [regexp -- $doneRe $out$err]
        && ![regexp -- [toolGet $FT(tool) failRe] $out$err]} {
        set code 0
    }
    # correção que abre ou fecha uma chave sem o par: conta como falha
    if {$code eq "0" && [toolGet $FT(tool) fixIndent 0]
        && ([catch {toolText $out} new0]
        || [braceBalance $new0] != [braceBalance $orig])} {
        set code 1
    }
    # a ferramenta falhou (o npm-groovy-lint chega a quebrar if/else sem
    # chaves): formata o texto original aqui mesmo, se ele tiver o que mudar
    set note ""
    if {$code ne "0" && [toolGet $FT(tool) fixIndent 0] && [winfo exists $ed]} {
        if {![catch {bfAll [edLang $ed] $orig c} alt] && $alt ne $orig} {
            set FT(alt) $alt
            set note "[runnerLabel $FT(tool)] falhou: só o recuo e os espaços foram formatados"
            if {!$FT(save)} {
                toolHeader Formatando ::qc::FT
                toolOutput ::qc::FT $out $err
                conAppend "■ $note\n" warn
            }
            set code 0
        }
    }
    if {$FT(save)} {
        formatSaveDone $code $out
        if {$note ne ""} {append ::qc::status "  ($note)"}
        array unset FT
        lintAfterSave
        return
    }
    if {$code ne "0"} {
        toolHeader Formatando ::qc::FT
        toolOutput ::qc::FT $out $err
        conAppend "■ [runnerLabel $FT(tool)] terminou com código de saída $code\n" stderr
        set ::qc::status "Erro ao formatar (veja a saída)"
    } elseif {![winfo exists $ed] || $ed ne $::qc::ed} {
        set ::qc::status "Formatação descartada: a aba mudou"
    } elseif {[$ed get 1.0 end-1c] ne $orig} {
        set ::qc::status "Formatação descartada: o texto mudou durante a formatação"
    } else {
        set new [formatResult $out]
        applyFormatted $ed $orig $new
        if {$note ne ""} {set ::qc::status $note}
    }
    array unset FT
}

# Fim da formatação disparada por "Formatar ao salvar": aplica e salva de
# novo, só se a aba e o texto ainda forem os mesmos.
proc qc::formatSaveDone {code out} {
    variable FT
    set ed $FT(ed)
    set f [expr {[winfo exists $ed] ? $::qc::TB($ed,file) : ""}]
    if {$code ne "0"} {
        set ::qc::status "Salvo: $f  (não formatado: [runnerLabel $FT(tool)]\
            terminou com código $code; Ctrl+Shift+F mostra os erros)"
        return
    }
    if {$ed ne $::qc::ed || [$ed get 1.0 end-1c] ne $FT(orig) || $f eq ""} return
    set new [formatResult $out]
    applyFormatted $ed $FT(orig) $new
    if {[$ed edit modified]} {
        saveTo $f
        set ::qc::status "Salvo e formatado: $f"
    } else {
        set ::qc::status "Salvo: $f"
    }
}

# Troca o texto old pelo formatado new mexendo só no que mudou (um passo de
# desfazer) e mantém o cursor na mesma linha.
proc qc::applyFormatted {ed old new} {
    if {[string index $old end] eq "\n"} {
        set new [string trimright $new \n]\n
    } else {
        set new [string trimright $new \n]
    }
    if {$new eq $old} {
        set ::qc::status "O código já está formatado"
        return
    }
    multiClear
    set ol [split $old \n]
    set nl [split $new \n]
    lassign [split [$ed index insert] .] cl cc
    atomic {
        if {[llength $ol] == [llength $nl]} {
            # mesmas linhas (só indentação/espaços): troca linha a linha
            set i 0
            foreach a $ol b $nl {
                incr i
                if {$a eq $b} {continue}
                $ed replace $i.0 "$i.0 lineend" $b
                if {$i == $cl} {
                    regexp {^[ \t]*} $a ia
                    regexp {^[ \t]*} $b ib
                    set ia [string length $ia]
                    set ib [string length $ib]
                    set cc [expr {$cc <= $ia ? min($cc, $ib) : max($ib, $cc + $ib - $ia)}]
                }
            }
        } else {
            # troca só o trecho entre as linhas iguais do início e do fim
            set no [llength $ol]
            set nn [llength $nl]
            set lim [expr {min($no, $nn) - 1}]
            set p 0
            while {$p < $lim && [lindex $ol $p] eq [lindex $nl $p]} {incr p}
            set s 0
            while {$p + $s < $lim && [lindex $ol end-$s] eq [lindex $nl end-$s]} {incr s}
            set pre [string length [join [lrange $ol 0 $p-1] \n]]
            if {$p > 0} {incr pre}
            set suf 0
            if {$s > 0} {
                set suf [expr {[string length [join [lrange $ol end-[expr {$s - 1}] end] \n]] + 1}]
            }
            set mid [string range $new $pre end-$suf]
            $ed replace "1.0 + $pre chars" "1.0 + [expr {[string length $old] - $suf}] chars" $mid
            if {$cl > $no - $s} {
                incr cl [expr {$nn - $no}]
            } elseif {$cl > $p} {
                set cl [expr {min($cl, $nn - $s)}]
            }
        }
    }
    $ed mark set insert $cl.$cc
    $ed see insert
    set ::qc::status "Código formatado"
}

# ---------------------------------------------------------------------------
# Terminal embutido
# ---------------------------------------------------------------------------
# Um emulador de terminal (xterm por padrão) roda incorporado num frame
# contêiner (requer X11). Fica ao lado da saída ou no lugar dela
# (cfg(termpos) = side | replace). cfg(termcmd) troca o comando; nele
# %W é o id da janela contêiner e %D a pasta inicial. Ex.:
#   urxvt -embed %W -cd %D        st -w %W
# O xterm é aberto bem maior que o painel e o Tk o reduz ao tamanho do
# contêiner (uma janela embutida não cresce além do tamanho inicial).

proc qc::buildTerminal {} {
    variable C
    set f [ttk::frame .pw.term]
    ttk::frame $f.head -style Head.TFrame
    ttk::label $f.head.l -text "Terminal" -style Head.TLabel -anchor w
    ttk::button $f.head.o -text "Saída" -style Head.TButton -takefocus 0 \
        -command {qc::showTerminal 0}
    ttk::button $f.head.r -text ⟳ -style Head.TButton -takefocus 0 \
        -command qc::termRestart
    ttk::button $f.head.x -text ✕ -style Head.TButton -takefocus 0 \
        -command {qc::showTerminal 0}
    pack $f.head.x $f.head.r -side right
    pack $f.head.l -side left -fill x -expand 1
    grid $f.head -sticky ew
    grid columnconfigure $f 0 -weight 1
    grid rowconfigure $f 1 -weight 1
    termContainer
}

# O Tk destrói o contêiner quando a janela embutida some (ex.: "exit" no
# shell); por isso ele é recriado a cada novo terminal.
proc qc::termContainer {} {
    set c .pw.term.c
    if {[winfo exists $c]} {return $c}
    frame $c -container 1 -background $::qc::C(conbg) -bd 0 -highlightthickness 0
    grid $c -row 1 -column 0 -sticky nsew
    # o teclado vai para o terminal enquanto o ponteiro estiver sobre ele
    # (é assim que o X entrega as teclas a uma janela embutida)
    bind $c <Enter> {qc::termHover 1 %d}
    bind $c <Leave> {qc::termHover 0 %d}
    return $c
}

proc qc::termHover {in detail} {
    variable T
    if {$detail eq "NotifyInferior"} {return}
    set c .pw.term.c
    if {$in} {
        if {[focus] ne $c} {set T(prevfocus) [focus]}
        focus $c
    } elseif {[focus] eq $c} {
        set p [expr {[info exists T(prevfocus)] ? $T(prevfocus) : ""}]
        if {$p eq "" || ![winfo exists $p] || ![winfo ismapped $p]} {set p $::qc::ed}
        focus $p
    }
}

proc qc::showTerminal {on} {
    set ::qc::cfg(terminal) $on
    applyTerminal
}

# Ctrl+' / Exibir > Terminal
proc qc::toggleTerminal {} {
    showTerminal [expr {!$::qc::cfg(terminal)}]
}

proc qc::applyTerminal {} {
    variable cfg
    if {$cfg(termpos) ni {side replace}} {set cfg(termpos) side}
    set want .pw.co
    if {$cfg(terminal)} {
        set want [expr {$cfg(termpos) eq "replace" ? ".pw.term" : ".pw.co .pw.term"}]
    }
    if {[.pw.bot panes] ne $want} {
        foreach p [.pw.bot panes] {.pw.bot forget $p}
        foreach p $want {.pw.bot add $p -weight 1}
        if {[llength $want] > 1} {
            update idletasks
            catch {.pw.bot sashpos 0 [expr {[winfo width .pw] / 2}]}
        }
    }
    if {$cfg(terminal) && ![termStart]} {
        set cfg(terminal) 0
        applyTerminal
        return
    }
    if {$cfg(terminal)} {
        pack forget .pw.co.head.t
    } else {
        pack .pw.co.head.t -side right -before .pw.co.head.l
        if {[string match .pw.term* [focus]]} {focus $::qc::ed}
    }
    if {$cfg(termpos) eq "replace"} {
        pack .pw.term.head.o -side right -after .pw.term.head.r
    } else {
        pack forget .pw.term.head.o
    }
}

# Pasta inicial: a pasta aberta, a do arquivo atual ou a pasta pessoal.
proc qc::termDir {} {
    variable cfg
    if {$cfg(folder) ne "" && [file isdirectory $cfg(folder)]} {return $cfg(folder)}
    if {$::qc::file ne ""} {return [file dirname [file normalize $::qc::file]]}
    return [homeDir]
}

proc qc::termDefaultCmd {wid} {
    variable C
    variable cfg
    return [list xterm -into $wid +sb -geometry 400x150 -title qconsole \
        -bg $C(conbg) -fg $C(confg) -fa [font actual QcMono -family] -fs $cfg(fontsize) \
        -xrm "XTerm*cursorColor: $C(caret)" -xrm "XTerm*internalBorder: 4" \
        -xrm "XTerm*borderWidth: 0" -xrm "XTerm*metaSendsEscape: true" \
        -xrm "XTerm*selectToClipboard: true"]
}

proc qc::termStart {} {
    variable T
    variable cfg
    if {[info exists T(chan)]} {return 1}
    if {[tk windowingsystem] ne "x11"} {
        set ::qc::status "O terminal embutido requer X11"
        return 0
    }
    set c [termContainer]
    update idletasks
    set wid [winfo id $c]
    set dir [termDir]
    if {[string trim $cfg(termcmd)] ne ""} {
        set cmd [string map [list %W $wid %D [list $dir]] $cfg(termcmd)]
        if {[catch {llength $cmd}]} {
            set ::qc::status "Comando do terminal inválido: $cfg(termcmd)"
            return 0
        }
    } elseif {[auto_execok xterm] eq ""} {
        set ::qc::status "xterm não encontrado (Exibir > Comando do terminal…)"
        return 0
    } else {
        set cmd [termDefaultCmd $wid]
    }
    set old [pwd]
    catch {cd $dir}
    set rc [withEnv $dir {catch {open |[list {*}$cmd 2>@1] r} ch}]
    cd $old
    if {$rc} {
        conAppend "Erro ao abrir o terminal: $ch\n" stderr
        return 0
    }
    fconfigure $ch -blocking 0
    chan event $ch readable [list qc::termRead $ch]
    set T(chan) $ch
    set T(pid) [pid $ch]
    return 1
}

# Mensagens do emulador vão para a saída; no fim (ex.: "exit" no shell)
# o painel do terminal é fechado.
proc qc::termRead {ch} {
    variable T
    set d [read $ch]
    if {[string trim $d] ne ""} {conAppend "terminal: $d" stderr}
    if {![eof $ch]} {return}
    catch {close $ch}
    if {[info exists T(chan)] && $T(chan) eq $ch} {
        unset T(chan) T(pid)
        showTerminal 0
    }
}

proc qc::termKill {} {
    variable T
    if {![info exists T(chan)]} {return}
    set ch $T(chan)
    set pids $T(pid)
    unset T(chan) T(pid)
    chan event $ch readable {}
    catch {exec kill {*}$pids}
    catch {close $ch}
    if {[string match .pw.term* [focus]]} {focus $::qc::ed}
    catch {destroy .pw.term.c}
}

proc qc::termRestart {} {
    termKill
    if {$::qc::cfg(terminal)} {
        applyTerminal
    } else {
        showTerminal 1
    }
}

proc qc::treeHideDialog {} {
    set w .treehide
    if {[winfo exists $w]} {raise $w; focus $w.f.e; return}
    toplevel $w -background $::qc::C(ui)
    wm title $w "Esconder no painel"
    wm transient $w .
    ttk::frame $w.f -padding 10
    ttk::label $w.f.l -text "Padrões separados por espaço (nomes ou globs):"
    ttk::entry $w.f.e -width 70 -textvariable ::qc::treeHideTmp
    ttk::label $w.f.h -style Status.TLabel -justify left -text \
        "ex.: .git build *.o *.class    ·    com /, relativo à pasta aberta: project/target\nvazio = mostra tudo"
    ttk::frame $w.f.b
    ttk::button $w.f.b.ok -text OK -command qc::treeHideApply
    ttk::button $w.f.b.no -text Cancelar -command [list destroy $w]
    pack $w.f.b.no $w.f.b.ok -side right -padx {6 0}
    pack $w.f -fill both -expand 1
    pack $w.f.l -anchor w
    pack $w.f.e -fill x -pady 4
    pack $w.f.h -anchor w
    pack $w.f.b -fill x -pady {8 0}
    bind $w <Return> qc::treeHideApply
    bind $w <Escape> [list destroy $w]
    set ::qc::treeHideTmp [join $::qc::cfg(treehide) " "]
    wm geometry $w +[expr {[winfo rootx .] + 200}]+[expr {[winfo rooty .] + 120}]
    focus $w.f.e
}

proc qc::treeHideApply {} {
    variable cfg
    if {[catch {llength $::qc::treeHideTmp}]} {
        set ::qc::status "Padrões inválidos (chaves ou aspas sem par)"
        return
    }
    destroy .treehide
    set cfg(treehide) [lsearch -all -inline -not -exact $::qc::treeHideTmp ""]
    refreshFolder
}

proc qc::termDialog {} {
    set w .termcfg
    if {[winfo exists $w]} {raise $w; focus $w.f.e; return}
    toplevel $w -background $::qc::C(ui)
    wm title $w "Comando do terminal"
    wm transient $w .
    ttk::frame $w.f -padding 10
    ttk::label $w.f.l -text "Comando (vazio = xterm com as cores do editor):"
    ttk::entry $w.f.e -width 60 -textvariable ::qc::termTmp
    ttk::label $w.f.h -style Status.TLabel -justify left -text \
        "%W = id da janela onde o terminal é embutido, %D = pasta inicial\nex.: urxvt -embed %W -cd %D    ·    st -w %W"
    ttk::frame $w.f.b
    ttk::button $w.f.b.ok -text OK -command qc::termDialogApply
    ttk::button $w.f.b.no -text Cancelar -command [list destroy $w]
    pack $w.f.b.no $w.f.b.ok -side right -padx {6 0}
    pack $w.f -fill both -expand 1
    pack $w.f.l -anchor w
    pack $w.f.e -fill x -pady 4
    pack $w.f.h -anchor w
    pack $w.f.b -fill x -pady {8 0}
    bind $w <Return> qc::termDialogApply
    bind $w <Escape> [list destroy $w]
    set ::qc::termTmp $::qc::cfg(termcmd)
    wm geometry $w +[expr {[winfo rootx .] + 200}]+[expr {[winfo rooty .] + 120}]
    focus $w.f.e
}

proc qc::termDialogApply {} {
    variable cfg
    set new [string trim $::qc::termTmp]
    destroy .termcfg
    if {$new eq $cfg(termcmd)} {return}
    set cfg(termcmd) $new
    if {[info exists ::qc::T(chan)]} {termRestart}
}

# ---------------------------------------------------------------------------
# Ajuda
# ---------------------------------------------------------------------------

proc qc::showShortcuts {} {
    variable C
    set w .shortcuts
    if {[winfo exists $w]} {raise $w; focus $w; return}
    # cada coluna: lista de grupos {título {atalho descrição ...}}
    set cols {
        {
            {"Executar" {
                "Ctrl+R / Ctrl+Enter"    "Executar arquivo"
                "Ctrl+Shift+R"           "Executar seleção"
                "Ctrl+Alt+R"             "Executar comando do projeto (.qconsole)"
                "Ctrl+Break"             "Interromper execução"
                "Ctrl+W"                 "Limpar saída"
                "Ctrl+E"                 "Opções de execução"
            }}
            {"Arquivos e abas" {
                "Ctrl+N / O / S"         "Novo / Abrir / Salvar"
                "Ctrl+Shift+S"           "Salvar como"
                "Ctrl+Shift+O"           "Abrir pasta"
                "Ctrl+B"                 "Painel de arquivos"
                "F2 / Del (no painel)"   "Renomear / excluir arquivo ou pasta"
                "Ctrl+Shift+M"           "Pré-visualização do Markdown"
                "Ctrl+Shift+E"           "Exportar Markdown para HTML"
                "Ctrl+' / Ctrl+`"        "Terminal"
                "Ctrl+F4"                "Fechar aba"
                "Ctrl+Tab / Ctrl+PgDn"   "Próxima aba"
                "Ctrl+Shift+Tab / PgUp"  "Aba anterior"
                "Ctrl+Shift+T"           "Desacoplar / acoplar aba"
                "Ctrl+\\ / Ctrl+|"       "Dividir o editor: ao lado / abaixo"
                "Ctrl+Q"                 "Sair"
            }}
        }
        {
            {"Navegação e busca" {
                "Ctrl+F / Ctrl+H"        "Localizar / Substituir"
                "F3 / Shift+F3"          "Próximo / Anterior"
                "Ctrl+G / Ctrl+L"        "Ir para linha"
                "Ctrl+Shift+L"           "Listar TODOs/FIXMEs"
                "F12 / Alt+←"            "Ir para definição / Voltar"
                "Ctrl+F12"               "Membros do tipo (campos e métodos)"
                "Shift+F6"               "Renomear símbolo em todos os arquivos"
                "Ctrl+P / Ctrl+Shift+N"  "Ir para arquivo (nome:linha, @símbolo)"
                "Ctrl+Alt+N"             "Ir para símbolo"
                "Ctrl+Shift+P"           "Procurar/substituir em arquivos"
                "Alt+letra / F10"        "Abrir menu (letra sublinhada)"
                "Ctrl+Clique"            "Ir para definição (nome sublinhado)"
            }}
            {"Edição" {
                "Ctrl+Z / Ctrl+Y"        "Desfazer / Refazer"
                "Ctrl+Shift+D"           "Duplicar linha"
                "Ctrl+Shift+↑ / ↓"       "Mover linha para cima / baixo"
                "Ctrl+Shift+\[ / \]"     "Recolher / expandir bloco"
                "Ctrl+/"                 "Comentar linhas"
                "Ctrl+Shift+U / Ctrl+U"  "Maiúsculas / Minúsculas"
                "Tab / Shift+Tab"        "Indentar / Desindentar"
                "Ctrl+Espaço"            "Completar palavra"
                "Ctrl+Shift+F"           "Formatar código"
                "F8"                     "Verificar código (linter)"
            }}
            {"Vários cursores" {
                "Ctrl+D"                 "Selecionar próxima ocorrência"
                "Alt+F3"                 "Selecionar todas as ocorrências"
                "Alt+Clique"             "Adicionar cursor"
                "Ctrl+Clique"            "Adicionar cursor (fora de um nome)"
                "Shift+Alt+↑ / ↓"        "Adicionar cursor acima / abaixo"
                "Esc"                    "Voltar a um cursor"
            }}
            {"Visualização" {
                "Ctrl+ + / - / 0"        "Tamanho da fonte"
            }}
            {"Git" {
                "Ctrl+Alt+D"             "Comparar com o HEAD"
                "Ctrl+Alt+H"             "Histórico do arquivo"
                "F7 / Shift+F7"          "Próxima / anterior diferença (comparação)"
                "Alt+→ / Alt+←"          "Levar a diferença da esquerda / da direita (comparação)"
                "Ctrl+F, F3"             "Localizar em todos os quadros (comparação)"
                "Ctrl+Alt+M"             "Resolver conflitos do git"
                "Ctrl+S (comparação)"    "Aplicar as alterações"
            }}
        }
    }
    toplevel $w -background $C(ui)
    wm title $w "Atalhos de teclado"
    wm transient $w .
    wm resizable $w 0 0
    set bold [font actual TkDefaultFont]
    dict set bold -weight bold
    set mono [list [font actual QcMono -family] [font actual TkDefaultFont -size]]
    ttk::frame $w.f -padding 14
    pack $w.f -fill both -expand 1
    set ci 0
    foreach col $cols {
        set c [ttk::frame $w.f.c$ci]
        grid $c -row 0 -column $ci -sticky nw -padx [expr {$ci ? {24 0} : 0}]
        set r 0
        foreach grp $col {
            lassign $grp title items
            label $c.h$r -text $title -font $bold -background $C(ui) -foreground $C(accent)
            grid $c.h$r -row $r -column 0 -columnspan 2 -sticky w -pady [expr {$r ? {10 2} : {0 2}}]
            incr r
            foreach {k d} $items {
                label $c.k$r -text $k -font $mono -background $C(ui) -foreground $C(edfg)
                ttk::label $c.d$r -text $d
                grid $c.k$r -row $r -column 0 -sticky w -padx {8 12}
                grid $c.d$r -row $r -column 1 -sticky w
                incr r
            }
        }
        incr ci
    }
    ttk::button $w.f.ok -text Fechar -command [list destroy $w]
    grid $w.f.ok -row 1 -column 0 -columnspan 2 -sticky e -pady {14 0}
    bind $w <Escape> [list destroy $w]
    bind $w <Return> [list destroy $w]
    wm geometry $w +[expr {[winfo rootx .] + 60}]+[expr {[winfo rooty .] + 40}]
    focus $w
}

proc qc::about {} {
    variable langs
    set ls {}
    foreach id $langs {lappend ls [lget name $id]}
    set rn [currentRunner]
    set exe [expr {$rn eq "" ? "" : [join [findExe $rn]]}]
    set detail "Editor simples para avaliação rápida de código.\n\n"
    append detail "Linguagens: [join $ls {, }]\nAtual: [lget name] · $::qc::interp\nComando: $exe\n\n"
    append detail "Tcl [info patchlevel] · Tk [package present Tk]"
    if {[llength $::qc::loadErrors]} {
        append detail "\n\nErros ao carregar linguagens:\n[join $::qc::loadErrors \n]"
    }
    tk_messageBox -parent . -title "Sobre" -message "qconsole $::qc::version" -detail $detail
}

# ---------------------------------------------------------------------------
# Markdown: leitura (parser), pré-visualização e exportação para HTML
# ---------------------------------------------------------------------------
# qc::md::parse converte o texto em uma lista de blocos; a mesma árvore é
# desenhada no painel de pré-visualização (qc::mdRender, widget text) e
# convertida em HTML (qc::md::toHtml). Cobre o CommonMark usual e as
# extensões do GitHub mais comuns: tabelas, ~~riscado~~, listas de tarefas
# e links automáticos.
#
# Blocos: {h linha nível inlines slug}  {p linha inlines}
#         {code linha linguagem texto}  {quote linha blocos}
#         {list linha ordenada início compacta itens}  (item: {tarefa blocos},
#          tarefa = "" | 0 | 1)
#         {hr linha}  {table linha alinhamentos cabeçalho linhas}
#         {html linha texto}
# Inlines: {t texto} {code texto} {em ...} {strong ...} {del ...}
#          {link href título inlines} {img src alt título} {br} {html texto}
# "linha" é a linha do fonte (1 = primeira), usada para sincronizar a
# rolagem do editor com a pré-visualização.

namespace eval qc::md {
    variable refs {} ;# definições [id]: url "título"
    variable slugs {} ;# ids dos títulos já usados (para âncoras únicas)
    variable punct {!"#$%&'()*+,-./:;<=>?@[\]^_`{|}~}
    # tags que começam um bloco HTML
    variable blockTags [join {
        address article aside blockquote center details dialog dd div dl dt
        fieldset figcaption figure footer form h[1-6] header hr iframe li main
        nav ol p pre section summary table tbody td tfoot th thead tr ul video
        audio picture script style
    } |]
}

proc qc::md::parse {text} {
    variable refs
    variable slugs
    set refs [dict create]
    set slugs [dict create]
    set lines [split [string map [list \r\n \n \r \n \t "    "] $text] \n]
    set defRe {^ {0,3}\[([^\]]+)\]:[ \t]*<?([^\s>]+)>?}
    append defRe {(?:[ \t]+(?:"([^"]*)"|'([^']*)'|\(([^)]*)\)))?[ \t]*$}
    # pré-passo: definições de referência (fora de blocos de código); a
    # linha vira branca para manter a numeração
    set fence ""
    set out {}
    foreach ln $lines {
        if {$fence ne ""} {
            if {[regexp -- $fence $ln]} {set fence ""}
        } elseif {[regexp {^ {0,3}(`{3,}|~{3,})} $ln -> f]} {
            set fence "^ {0,3}[string repeat [string index $f 0] [string length $f]]"
        } elseif {[regexp $defRe $ln -> id href t1 t2 t3]} {
            set key [norm $id]
            if {![dict exists $refs $key]} {
                dict set refs $key [list [unescape $href] "$t1$t2$t3"]
            }
            set ln ""
        }
        lappend out $ln
    }
    return [blocks $out 1]
}

proc qc::md::norm {label} {
    return [string tolower [regsub -all {\s+} [string trim $label] " "]]
}

proc qc::md::unescape {s} {
    return [regsub -all {\\([[:punct:]])} $s {\1}]
}

proc qc::md::blank {ln} {
    return [expr {[string trim $ln] eq ""}]
}

# Marcador de lista: {recuo marcador espaços resto} ou "".
proc qc::md::listMarker {ln} {
    if {[regexp {^( {0,3})([-*+]|[0-9]{1,9}[.)])(?:([ ]+)(.*))?$} $ln -> ind mk sp rest]} {
        return [list $ind $mk $sp $rest]
    }
    return ""
}

# Mesmo tipo de lista: mesmo marcador (-, *, +) ou mesmo delimitador (. ou )).
proc qc::md::sameList {a b} {
    set oa [string is digit [string index $a 0]]
    set ob [string is digit [string index $b 0]]
    if {$oa != $ob} {return 0}
    return [expr {[string index $a end] eq [string index $b end]}]
}

# A linha começa um bloco que interrompe um parágrafo?
proc qc::md::startsBlock {ln} {
    variable blockTags
    if {[regexp {^ {0,3}(?:`{3,}|~{3,}|#{1,6}(?:[ \t]|$)|>)} $ln]} {return 1}
    if {[regexp {^ {0,3}([-*_])(?:[ \t]*\1){2,}[ \t]*$} $ln]} {return 1}
    set m [listMarker $ln]
    if {$m ne "" && [string trim [lindex $m 3]] ne ""} {return 1}
    if {[regexp -nocase "^ {0,3}<(?:/?(?:$blockTags)(?:\[\\s/>\]|\$)|!--)" $ln]} {return 1}
    return 0
}

proc qc::md::isHr {ln} {
    return [regexp {^ {0,3}([-*_])(?:[ \t]*\1){2,}[ \t]*$} $ln]
}

proc qc::md::slug {inl} {
    variable slugs
    set s [string tolower [plain $inl]]
    set s [regsub -all {[^[:alnum:] _-]} $s ""]
    set s [regsub -all { } [string trim $s] -]
    if {$s eq ""} {set s secao}
    set base $s
    set k 0
    while {[dict exists $slugs $s]} {set s $base-[incr k]}
    dict set slugs $s 1
    return $s
}

# Linhas -> blocos. base = número (no fonte) da primeira linha.
proc qc::md::blocks {lines base} {
    variable blockTags
    set out {}
    set n [llength $lines]
    set i 0
    while {$i < $n} {
        set ln [lindex $lines $i]
        set L [expr {$base + $i}]
        if {[blank $ln]} {incr i; continue}

        # bloco cercado ``` / ~~~
        if {[regexp {^( {0,3})(`{3,}|~{3,})([^`]*)$} $ln -> ind f info]} {
            set close "^ {0,3}[string repeat [string index $f 0] [string length $f]]\[[string index $f 0]\]*\[ \t\]*\$"
            set body {}
            set strip [string length $ind]
            incr i
            while {$i < $n && ![regexp -- $close [lindex $lines $i]]} {
                set l [lindex $lines $i]
                if {$strip} {regsub "^ {0,$strip}" $l "" l}
                lappend body $l
                incr i
            }
            incr i
            lappend out [list code $L [lindex [regexp -inline {\S+} $info] 0] [join $body \n]]
            continue
        }

        # código indentado (4 espaços)
        if {[string match "    *" $ln]} {
            set body {}
            while {$i < $n} {
                set l [lindex $lines $i]
                if {[string match "    *" $l]} {
                    lappend body [string range $l 4 end]
                } elseif {[blank $l]} {
                    lappend body ""
                } else {
                    break
                }
                incr i
            }
            while {[llength $body] && [blank [lindex $body end]]} {set body [lrange $body 0 end-1]}
            lappend out [list code $L "" [join $body \n]]
            continue
        }

        # título # ... ######
        if {[regexp {^ {0,3}(#{1,6})(?:[ \t]+(.*))?$} $ln -> h t]} {
            set t [string trim [regsub {(?:^|[ \t]+)#+[ \t]*$} $t ""]]
            set inl [inl $t]
            lappend out [list h $L [string length $h] $inl [slug $inl]]
            incr i
            continue
        }

        # linha horizontal
        if {[isHr $ln]} {
            lappend out [list hr $L]
            incr i
            continue
        }

        # tabela (cabeçalho | ... seguido de |---|:---:|)
        if {
            [string first | $ln] >= 0 && $i + 1 < $n
            && [string first | [lindex $lines $i+1]] >= 0
            && [regexp {^ {0,3}\|?[ \t]*:?-+:?[ \t]*(?:\|[ \t]*:?-+:?[ \t]*)*\|?[ \t]*$} [lindex $lines $i+1]]
        } {
            set head [splitRow $ln]
            set aligns {}
            foreach c [splitRow [lindex $lines $i+1]] {
                set c [string trim $c]
                set l [string match :* $c]
                set r [string match *: $c]
                lappend aligns [expr {$l && $r ? "center" : ($r ? "right" : ($l ? "left" : ""))}]
            }
            if {[llength $aligns] == [llength $head]} {
                set nc [llength $head]
                set rows {}
                incr i 2
                while {$i < $n} {
                    set l [lindex $lines $i]
                    if {[blank $l] || [string first | $l] < 0 || [startsBlock $l]} {break}
                    set cells [lrange [concat [splitRow $l] [lrepeat $nc ""]] 0 $nc-1]
                    lappend rows [lmap c $cells {inl [string trim $c]}]
                    incr i
                }
                lappend out [list table $L $aligns [lmap c $head {inl [string trim $c]}] $rows]
                continue
            }
        }

        # citação
        if {[regexp {^ {0,3}>} $ln]} {
            set sub {}
            while {$i < $n} {
                set l [lindex $lines $i]
                if {[regexp {^ {0,3}> ?(.*)$} $l -> r]} {
                    lappend sub $r
                } elseif {
                    ![blank $l] && [llength $sub] && ![blank [lindex $sub end]]
                    && ![startsBlock $l] && ![isHr $l]
                } {
                    lappend sub $l ;# continuação "preguiçosa"
                } else {
                    break
                }
                incr i
            }
            lappend out [list quote $L [blocks $sub $L]]
            continue
        }

        # lista
        set m [listMarker $ln]
        if {$m ne ""} {
            lassign $m - mk0
            set ordered [string is digit [string index $mk0 0]]
            set start [expr {$ordered ? [scan [string range $mk0 0 end-1] %d] : 1}]
            set items {}
            set tight 1
            while {$i < $n} {
                set m [listMarker [lindex $lines $i]]
                if {$m eq "" || ![sameList $mk0 [lindex $m 1]]} {break}
                lassign $m ind mk sp rest
                set Li [expr {$base + $i}]
                set W [expr {[string length $ind] + [string length $mk] + 1}]
                if {$rest ne "" && [string length $sp] <= 4} {
                    incr W [expr {[string length $sp] - 1}]
                } elseif {$rest ne ""} {
                    set rest "[string repeat " " [expr {[string length $sp] - 1}]]$rest"
                }
                set task ""
                if {[regexp {^\[([ xX])\](?:[ ]+(.*))?$} $rest -> x r2]} {
                    set task [expr {$x ne " "}]
                    set rest $r2
                }
                set sub [list $rest]
                incr i
                while {$i < $n} {
                    set l [lindex $lines $i]
                    if {[blank $l]} {
                        lappend sub ""
                    } elseif {[regexp {^ *} $l sp2] && [string length $sp2] >= $W} {
                        lappend sub [string range $l $W end]
                    } elseif {
                        ![blank [lindex $sub end]] && ![startsBlock $l] && ![isHr $l]
                        && [listMarker $l] eq ""
                    } {
                        lappend sub [string trimleft $l] ;# continuação "preguiçosa"
                    } else {
                        break
                    }
                    incr i
                }
                set trail 0
                while {[llength $sub] > 1 && [blank [lindex $sub end]]} {
                    set sub [lrange $sub 0 end-1]
                    incr trail
                }
                # linha em branco entre blocos do próprio item: lista "solta"
                for {set k 1} {$k < [llength $sub] - 1} {incr k} {
                    if {[blank [lindex $sub $k]] && ![string match " *" [lindex $sub $k+1]]} {
                        set tight 0
                    }
                }
                lappend items [list $task [blocks $sub $Li]]
                if {$trail && $i < $n} {
                    set m2 [listMarker [lindex $lines $i]]
                    if {$m2 ne "" && [sameList $mk0 [lindex $m2 1]]} {set tight 0}
                }
            }
            lappend out [list list $L $ordered $start $tight $items]
            continue
        }

        # bloco HTML: até a próxima linha em branco
        if {[regexp -nocase "^ {0,3}<(?:/?(?:$blockTags)(?:\[\\s/>\]|\$)|!--)" $ln]} {
            set body {}
            while {$i < $n && ![blank [lindex $lines $i]]} {
                lappend body [lindex $lines $i]
                incr i
            }
            lappend out [list html $L [join $body \n]]
            continue
        }

        # parágrafo (ou título sublinhado com === / ---)
        set para [list [string trimleft $ln]]
        set level 0
        incr i
        while {$i < $n} {
            set l [lindex $lines $i]
            if {[blank $l]} {break}
            if {[regexp {^ {0,3}(=+|-+)[ \t]*$} $l -> u]} {
                set level [expr {[string index $u 0] eq "=" ? 1 : 2}]
                incr i
                break
            }
            if {[startsBlock $l] || [isHr $l]} {break}
            lappend para [string trimleft $l]
            incr i
        }
        set text [join $para \n]
        if {$level} {
            set inl [inl [string trim $text]]
            lappend out [list h $L $level $inl [slug $inl]]
        } else {
            lappend out [list p $L [inl [string trimright $text]]]
        }
    }
    return $out
}

# Células de uma linha de tabela (| a | b |); \| é um | literal.
proc qc::md::splitRow {ln} {
    set ln [string trim $ln]
    if {[string index $ln 0] eq "|"} {set ln [string range $ln 1 end]}
    if {[string index $ln end] eq "|" && [string index $ln end-1] ne "\\"} {
        set ln [string range $ln 0 end-1]
    }
    set cells {}
    set cur ""
    set tick 0
    set n [string length $ln]
    for {set i 0} {$i < $n} {incr i} {
        set c [string index $ln $i]
        if {$c eq "\\" && [string index $ln $i+1] eq "|"} {
            append cur |
            incr i
        } elseif {$c eq "`"} {
            set tick [expr {!$tick}]
            append cur $c
        } elseif {$c eq "|" && !$tick} {
            lappend cells $cur
            set cur ""
        } else {
            append cur $c
        }
    }
    lappend cells $cur
    return $cells
}

# --- inlines ---------------------------------------------------------------

proc qc::md::inl {s} {
    variable punct
    set out {}
    set buf ""
    set n [string length $s]
    set i 0
    while {$i < $n} {
        if {![regexp -start $i -indices {[\\`*_~\[!<\nh&]} $s r]} {
            append buf [string range $s $i end]
            break
        }
        set j [lindex $r 0]
        append buf [string range $s $i $j-1]
        set i $j
        set c [string index $s $i]
        switch -- $c {
            "\\" {
                set d [string index $s $i+1]
                if {$d eq "\n"} {
                    emit out buf
                    lappend out br
                    incr i 2
                } elseif {$d ne "" && [string first $d $punct] >= 0} {
                    append buf $d
                    incr i 2
                } else {
                    append buf "\\"
                    incr i
                }
            }
            "\n" {
                if {[regexp {  +$} $buf]} {
                    set buf [string trimright $buf " "]
                    emit out buf
                    lappend out br
                } else {
                    set buf "[string trimright $buf " "]\n"
                }
                incr i
                while {[string index $s $i] eq " "} {incr i}
            }
            "`" {
                set k $i
                while {[string index $s $k] eq "`"} {incr k}
                set run [expr {$k - $i}]
                set tick [string repeat ` $run]
                set p $k
                set found -1
                while {[set q [string first $tick $s $p]] >= 0} {
                    set e $q
                    while {[string index $s $e] eq "`"} {incr e}
                    if {$e - $q == $run} {set found $q; break}
                    set p $e
                }
                if {$found < 0} {
                    append buf $tick
                    set i $k
                    continue
                }
                set code [string map {\n " "} [string range $s $k $found-1]]
                if {[regexp {^ .*[^ ].* $} $code]} {set code [string range $code 1 end-1]}
                emit out buf
                lappend out [list code $code]
                set i [expr {$found + $run}]
            }
            "*" - "_" - "~" {
                set k $i
                while {[string index $s $k] eq $c} {incr k}
                set run [expr {$k - $i}]
                set prev [string index $s $i-1]
                set next [string index $s $k]
                set ok [expr {$next ne "" && ![string is space $next]}]
                if {$c eq "_" && $prev ne "" && [string is alnum $prev]} {set ok 0}
                if {$c eq "~" && $run != 2} {set ok 0}
                set done 0
                if {$ok} {
                    if {$c eq "~"} {
                        set tries {2}
                    } elseif {$run >= 3} {
                        set tries {3 2 1}
                    } elseif {$run == 2} {
                        set tries {2 1}
                    } else {
                        set tries {1}
                    }
                    foreach len $tries {
                        set from [expr {$k}]
                        set q [findClose $s $from $c $len 0]
                        if {$q < 0} {continue}
                        set inner [inl [string range $s $from $q-1]]
                        append buf [string range $s $i [expr {$k - $len - 1}]]
                        emit out buf
                        switch -- $len {
                            3 {lappend out [list strong [list em {*}$inner]]}
                            2 {lappend out [list [expr {$c eq "~" ? "del" : "strong"}] {*}$inner]}
                            1 {lappend out [list em {*}$inner]}
                        }
                        set i [expr {$q + $len}]
                        set done 1
                        break
                    }
                }
                if {!$done} {
                    append buf [string range $s $i $k-1]
                    set i $k
                }
            }
            "!" - "\[" {
                set img [expr {$c eq "!"}]
                if {$img && [string index $s $i+1] ne "\["} {
                    append buf !
                    incr i
                    continue
                }
                set lk [linkAt $s [expr {$i + $img}]]
                if {$lk eq ""} {
                    append buf $c
                    incr i
                    continue
                }
                lassign $lk end text href title
                emit out buf
                if {$img} {
                    lappend out [list img $href [plain [inl $text]] $title]
                } else {
                    lappend out [list link $href $title {*}[inl $text]]
                }
                set i $end
            }
            "<" {
                set rest [string range $s $i end]
                if {[regexp {^<((?:https?|ftp|mailto|file):[^\s<>]*)>} $rest all u]} {
                    emit out buf
                    lappend out [list link $u "" [list t $u]]
                    incr i [string length $all]
                } elseif {[regexp {^<([^\s<>@]+@[^\s<>@]+\.[^\s<>@]+)>} $rest all u]} {
                    emit out buf
                    lappend out [list link mailto:$u "" [list t $u]]
                    incr i [string length $all]
                } elseif {[regexp {^<(?:/?[A-Za-z][A-Za-z0-9-]*(?:\s+[^<>]*)?/?|!--(?:[^-]|-[^-])*--)>} $rest all]} {
                    emit out buf
                    lappend out [list html $all]
                    incr i [string length $all]
                } else {
                    append buf <
                    incr i
                }
            }
            "h" {
                set prev [string index $s $i-1]
                if {
                    ($prev eq "" || ![string is alnum $prev])
                    && [regexp {^https?://[^\s<>]+} [string range $s $i end] u]
                } {
                    set u [regsub {[.,;:!?'"*_~]+$} $u ""]
                    while {
                        [string index $u end] eq ")"
                        && [regexp -all {\)} $u] > [regexp -all {\(} $u]
                    } {
                        set u [string range $u 0 end-1]
                    }
                    emit out buf
                    lappend out [list link $u "" [list t $u]]
                    incr i [string length $u]
                } else {
                    append buf h
                    incr i
                }
            }
            "&" {
                if {[regexp {^&(?:[A-Za-z][A-Za-z0-9]*|#[0-9]{1,7}|#[xX][0-9a-fA-F]{1,6});} \
                        [string range $s $i end] ent]} {
                    append buf [entity $ent]
                    incr i [string length $ent]
                } else {
                    append buf &
                    incr i
                }
            }
        }
    }
    emit out buf
    return $out
}

proc qc::md::emit {outVar bufVar} {
    upvar 1 $outVar out $bufVar buf
    if {$buf ne ""} {
        lappend out [list t $buf]
        set buf ""
    }
}

# Entidade HTML -> caractere (as desconhecidas ficam como estão).
proc qc::md::entity {e} {
    set map {
        &amp; & &lt; < &gt; > &quot; \" &apos; ' &nbsp;   &copy; ©
        &reg; ® &trade; ™ &mdash; — &ndash; – &hellip; …
        &laquo; « &raquo; » &larr; ← &rarr; → &uarr; ↑
        &darr; ↓ &times; × &deg; ° &middot; · &bull; •
        &euro; € &check; ✓
    }
    if {[dict exists $map $e]} {return [dict get $map $e]}
    if {[regexp {^&#[xX]([0-9a-fA-F]+);$} $e -> h]} {
        scan $h %x v
    } elseif {![regexp {^&#([0-9]+);$} $e -> v]} {
        return $e
    }
    set v [scan $v %d]
    if {$v <= 0 || $v > 0x10FFFF} {return �}
    return [format %c $v]
}

# Fecho de uma ênfase com "len" caracteres c, a partir de "from". Aberturas
# no meio (ex.: o ** de "*a **b** c*") são puladas junto com o fecho delas.
proc qc::md::findClose {s from c len depth} {
    if {$depth > 20} {return -1}
    set p $from
    set n [string length $s]
    while {$p < $n} {
        set q [string first $c $s $p]
        if {$q < 0} {return -1}
        # pula código inline e escapes
        set k [string first ` $s $p]
        if {$k >= 0 && $k < $q} {
            set e $k
            while {[string index $s $e] eq "`"} {incr e}
            set q2 [string first [string range $s $k $e-1] $s $e]
            set p [expr {$q2 >= 0 ? $q2 + ($e - $k) : $e}]
            continue
        }
        if {[string index $s $q-1] eq "\\"} {
            set p [expr {$q + 1}]
            continue
        }
        set e $q
        while {[string index $s $e] eq $c} {incr e}
        set run [expr {$e - $q}]
        set before [string index $s $q-1]
        set after [string index $s $e]
        set canClose [expr {$q > $from && ![string is space $before]}]
        if {$c eq "_" && $after ne "" && [string is alnum $after]} {set canClose 0}
        if {$canClose && ($run == $len || ($run == 3 && $c ne "~"))} {return $q}
        set canOpen [expr {$after ne "" && ![string is space $after]}]
        if {$c eq "_" && [string is alnum $before]} {set canOpen 0}
        if {$canOpen && !$canClose && $c ne "~" || $canOpen && $c eq "~" && $run == 2 && !$canClose} {
            # abertura interna: pula até o fecho dela
            set q2 [findClose $s $e $c [expr {min($run, 2)}] [expr {$depth + 1}]]
            if {$q2 >= 0} {
                set p [expr {$q2 + min($run, 2)}]
                continue
            }
        }
        set p $e
    }
    return -1
}

# [texto](destino "título"), [texto][ref], [texto][] ou [texto] em s[i].
# Retorna {fim texto href título} ou "".
proc qc::md::linkAt {s i} {
    variable refs
    set n [string length $s]
    set depth 0
    for {set j $i} {$j < $n} {incr j} {
        set ch [string index $s $j]
        if {$ch eq "\\"} {
            incr j
        } elseif {$ch eq "`"} {
            set e $j
            while {[string index $s $e] eq "`"} {incr e}
            set q [string first [string range $s $j $e-1] $s $e]
            if {$q >= 0} {set j [expr {$q + ($e - $j) - 1}]}
        } elseif {$ch eq "\["} {
            incr depth
        } elseif {$ch eq "\]"} {
            incr depth -1
            if {$depth == 0} {break}
        }
    }
    if {$j >= $n} {return ""}
    set text [string range $s $i+1 $j-1]
    set k [expr {$j + 1}]
    if {[string index $s $k] eq "("} {
        set d 0
        for {set m $k} {$m < $n} {incr m} {
            set ch [string index $s $m]
            if {$ch eq "\\"} {
                incr m
            } elseif {$ch eq "("} {
                incr d
            } elseif {$ch eq ")"} {
                incr d -1
                if {$d == 0} {break}
            }
        }
        if {$m < $n} {
            set inside [string trim [string range $s $k+1 $m-1]]
            if {
                [regexp {^<([^>]*)>(?:\s+(.*))?$} $inside -> href rest]
                || [regexp {^(\S*)(?:\s+(.*))?$} $inside -> href rest]
            } {
                set title ""
                regexp {^["'(](.*)["')]$} [string trim $rest] -> title
                return [list [expr {$m + 1}] $text [unescape $href] $title]
            }
        }
    }
    set key $text
    set end $k
    if {[regexp {^\[([^\]]*)\]} [string range $s $k end] all id]} {
        if {$id ne ""} {set key $id}
        set end [expr {$k + [string length $all]}]
    }
    set key [norm $key]
    if {$key ne "" && [dict exists $refs $key]} {
        lassign [dict get $refs $key] href title
        return [list $end $text $href $title]
    }
    return ""
}

# Texto puro de uma lista de inlines.
proc qc::md::plain {nodes} {
    set out ""
    foreach nd $nodes {
        switch -- [lindex $nd 0] {
            t - code {append out [lindex $nd 1]}
            br {append out " "}
            em - strong - del {append out [plain [lrange $nd 1 end]]}
            link {append out [plain [lrange $nd 3 end]]}
            img {append out [lindex $nd 2]}
        }
    }
    return $out
}

# --- destaque de sintaxe em blocos de código ---------------------------------
# Usa os tokens da linguagem do tcode indicada na cerca (```tcl, ```scheme,
# ```sh...). Retorna {tag início fim} (deslocamentos de caractere, fim
# exclusivo) e o dicionário de estilos.

proc qc::md::langId {info} {
    set info [string tolower $info]
    if {$info eq ""} {return ""}
    if {$info in $::qc::langs} {return $info}
    set alias {console shell shell shell bash shell zsh shell scheme scheme
               guile scheme-guile chez scheme-chez kawa scheme-kawa
               racket scheme lisp scheme ml ocaml tk tcl sc scala}
    if {[dict exists $alias $info]} {
        set id [::qc::langAlias [dict get $alias $info]]
        if {$id in $::qc::langs} {return $id}
    }
    foreach id $::qc::langs {
        if {".$info" in [::qc::lget ext $id]} {return $id}
    }
    return ""
}

proc qc::md::hlSpec {id} {
    variable HS
    if {[info exists HS($id)]} {return $HS($id)}
    if {$id ni $::qc::inited} {
        lappend ::qc::inited $id
        set h [::qc::hook init $id]
        if {$h ne ""} {catch {$h}}
    }
    set d [::qc::ldict $id]
    set parts {}
    set specs {}
    set g 1
    foreach {tag re} [dict get $d tokens] {
        if {[catch {regexp -about -- $re} ab]} {continue}
        set n [lindex $ab 0]
        lappend parts "($re)"
        lappend specs [list $tag $g [expr {$n > 0}]]
        incr g [expr {$n + 1}]
    }
    set words [dict create]
    dict for {tag list} [dict get $d words] {
        foreach w $list {dict set words $w $tag}
    }
    set HS($id) [dict create re "(?w)[join $parts |]" specs $specs nf $g \
        words $words defWords [dict get $d defWords] defTag [dict get $d defTag] \
        capType [dict get $d capType] numRe [dict get $d numberWord] \
        styles [dict merge $::qc::S [dict get $d styles]]]
    return $HS($id)
}

proc qc::md::hlCode {id text} {
    if {$id eq "" || $id eq "markdown"} {return {}}
    set H [hlSpec $id]
    if {[dict get $H specs] eq ""} {return {}}
    set nf [dict get $H nf]
    set words [dict get $H words]
    set emb [::qc::lget embed $id]
    set eh [expr {[llength $emb] ? [::qc::hook embed $id] : ""}]
    set out {}
    set defNext 0
    set m [regexp -all -inline -indices -- [dict get $H re] $text]
    for {set i 0} {$i < [llength $m]} {incr i $nf} {
        set tag ""
        foreach spec [dict get $H specs] {
            lassign $spec t g inner
            set r [lindex $m [expr {$i + $g}]]
            if {[lindex $r 0] < 0} {continue}
            set tag $t
            if {$inner} {
                set r2 [lindex $m [expr {$i + $g + 1}]]
                if {[lindex $r2 0] >= 0} {set r $r2}
            }
            break
        }
        if {$tag eq ""} {continue}
        lassign $r a z
        if {$tag eq "word"} {
            set w [string range $text $a $z]
            if {[dict get $H numRe] ne "" && [regexp -- [dict get $H numRe] $w]} {
                set tag number
            } elseif {[dict exists $words $w]} {
                set tag [dict get $words $w]
                set defNext [expr {$w in [dict get $H defWords]}]
            } elseif {$defNext} {
                set tag [dict get $H defTag]
                set defNext 0
            } elseif {[dict get $H capType] ne "" && [string is upper [string index $w 0]]} {
                set tag [dict get $H capType]
            } else {
                continue
            }
        } elseif {$tag eq "brace"} {
            continue
        } else {
            set defNext 0
        }
        if {$eh ne "" && $tag in $emb} {
            # outra linguagem dentro do token (hook embed)
            # (faixas sem sobreposição: as de dentro de outra ficam de fora)
            if {![catch {$eh $tag [string range $text $a $z]} ems]} {
                set last 0
                foreach em [lsort -integer -index 1 $ems] {
                    lassign $em et ia ie
                    if {$ia < $last || $ie <= $ia} {continue}
                    set last $ie
                    lappend out [list $et [expr {$a + $ia}] [expr {$a + $ie}]]
                }
            }
            continue
        }
        lappend out [list $tag $a [expr {$z + 1}]]
    }
    return $out
}

# Destaque de um trecho em outra linguagem (para o hook embed): faixas
# {tag início fim} (fim exclusivo, deslocadas de base), com os
# sub-destaques da linguagem (ex.: interpolação em strings). Linguagem
# não registrada: nada.
proc qc::embedLex {id text {base 0}} {
    if {$id ni $::qc::langs || $text eq ""} {return {}}
    set sub [lget sub $id]
    set out {}
    foreach r [md::hlCode $id $text] {
        lassign $r t a e
        lappend out [list $t [expr {$a + $base}] [expr {$e + $base}]]
        if {![dict exists $sub $t]} {continue}
        set str [string range $text $a $e-1]
        foreach {cond st sre} [dict get $sub $t] {
            if {![regexp -- $cond $str]} {continue}
            foreach sr [regexp -all -inline -indices -- $sre $str] {
                lassign $sr ia iz
                lappend out [list $st [expr {$a + $ia + $base}] [expr {$a + $iz + 1 + $base}]]
            }
        }
    }
    return $out
}

# --- HTML ------------------------------------------------------------------

proc qc::md::esc {s} {
    return [string map {& &amp; < &lt; > &gt; \" &quot;} $s]
}

proc qc::md::htmlInl {nodes} {
    set out ""
    foreach nd $nodes {
        switch -- [lindex $nd 0] {
            t {append out [esc [lindex $nd 1]]}
            code {append out "<code>[esc [lindex $nd 1]]</code>"}
            br {append out "<br>\n"}
            html {append out [lindex $nd 1]}
            em - strong - del {
                set t [lindex $nd 0]
                append out "<$t>[htmlInl [lrange $nd 1 end]]</$t>"
            }
            link {
                lassign $nd - href title
                set a "<a href=\"[esc $href]\""
                if {$title ne ""} {append a " title=\"[esc $title]\""}
                append out "$a>[htmlInl [lrange $nd 3 end]]</a>"
            }
            img {
                lassign $nd - src alt title
                set a "<img src=\"[esc $src]\" alt=\"[esc $alt]\""
                if {$title ne ""} {append a " title=\"[esc $title]\""}
                append out "$a>"
            }
        }
    }
    return $out
}

proc qc::md::htmlCode {lang text} {
    set id [langId $lang]
    set cls [expr {$lang ne "" ? " class=\"language-[esc $lang]\"" : ""}]
    set out "<pre><code$cls>"
    set p 0
    if {$id ne ""} {
        set styles [dict get [hlSpec $id] styles]
        foreach r [hlCode $id $text] {
            lassign $r tag a z
            append out [esc [string range $text $p $a-1]]
            set css ""
            if {[dict exists $styles $tag]} {
                lassign [dict get $styles $tag] color st
                if {$color ne ""} {append css "color:$color;"}
                if {$st eq "B"} {append css "font-weight:bold;"}
                if {$st eq "I"} {append css "font-style:italic;"}
            }
            set chunk [esc [string range $text $a $z-1]]
            append out [expr {$css ne "" ? "<span style=\"$css\">$chunk</span>" : $chunk}]
            set p $z
        }
    }
    append out [esc [string range $text $p end]] "</code></pre>\n"
    return $out
}

proc qc::md::htmlBlocks {blocks {tight 0}} {
    set out ""
    foreach b $blocks {
        switch -- [lindex $b 0] {
            h {
                lassign $b - - lv inl id
                append out "<h$lv id=\"[esc $id]\">[htmlInl $inl]</h$lv>\n"
            }
            p {
                set c [htmlInl [lindex $b 2]]
                append out [expr {$tight ? "$c\n" : "<p>$c</p>\n"}]
            }
            code {append out [htmlCode [lindex $b 2] [lindex $b 3]]}
            quote {append out "<blockquote>\n[htmlBlocks [lindex $b 2]]</blockquote>\n"}
            hr {append out "<hr>\n"}
            html {append out [lindex $b 2] \n}
            list {
                lassign $b - - ordered start tgt items
                set tasks 0
                foreach it $items {if {[lindex $it 0] ne ""} {set tasks 1}}
                set cls [expr {$tasks ? " class=\"task-list\"" : ""}]
                if {$ordered} {
                    set st [expr {$start != 1 ? " start=\"$start\"" : ""}]
                    append out "<ol$st$cls>\n"
                } else {
                    append out "<ul$cls>\n"
                }
                foreach it $items {
                    lassign $it task sub
                    append out "<li>"
                    if {$task ne ""} {
                        append out "<input type=\"checkbox\" disabled[expr {$task ? " checked" : ""}]> "
                    }
                    set inner [htmlBlocks $sub $tgt]
                    append out [expr {$tgt ? [string trimright $inner \n] : "\n$inner"}] "</li>\n"
                }
                append out [expr {$ordered ? "</ol>\n" : "</ul>\n"}]
            }
            table {
                lassign $b - - aligns head rows
                append out "<table>\n<thead>\n<tr>"
                foreach c $head a $aligns {
                    set st [expr {$a ne "" ? " style=\"text-align:$a\"" : ""}]
                    append out "<th$st>[htmlInl $c]</th>"
                }
                append out "</tr>\n</thead>\n<tbody>\n"
                foreach r $rows {
                    append out "<tr>"
                    foreach c $r a $aligns {
                        set st [expr {$a ne "" ? " style=\"text-align:$a\"" : ""}]
                        append out "<td$st>[htmlInl $c]</td>"
                    }
                    append out "</tr>\n"
                }
                append out "</tbody>\n</table>\n"
            }
        }
    }
    return $out
}

# Documento HTML completo. base: pasta para resolver caminhos relativos
# (usada na cópia temporária aberta no navegador).
proc qc::md::toHtml {text {title ""} {base ""}} {
    set blocks [parse $text]
    if {$title eq ""} {
        foreach b $blocks {
            if {[lindex $b 0] eq "h"} {set title [plain [lindex $b 3]]; break}
        }
    }
    set head "<meta charset=\"utf-8\">\n"
    append head "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n"
    append head "<meta name=\"generator\" content=\"qconsole $::qc::version\">\n"
    if {$base ne ""} {
        set u [string map {% %25 " " %20 # %23 ? %3F} [file normalize $base]]
        append head "<base href=\"file://$u/\">\n"
    }
    append head "<title>[esc $title]</title>\n"
    set body [htmlBlocks $blocks]
    append out "<!DOCTYPE html>\n<html>\n<head>\n$head<style>\n[css]</style>\n</head>\n" \
        "<body>\n<main class=\"markdown-body\">\n$body</main>\n</body>\n</html>\n"
    return $out
}

proc qc::md::css {} {
    return {:root {
  --fg: #1f2328; --muted: #59636e; --bg: #ffffff; --border: #d1d9e0;
  --code-bg: #eff1f3; --link: #0969da; --row: #f6f8fa; --pre-bg: #2b2b2b; --pre-fg: #a9b7c6;
}
@media (prefers-color-scheme: dark) {
  :root {
    --fg: #e6edf3; --muted: #9198a1; --bg: #0d1117; --border: #3d444d;
    --code-bg: #262c36; --link: #4493f8; --row: #151b23; --pre-bg: #1e1f22;
  }
}
html { background: var(--bg); color: var(--fg); }
body {
  margin: 0; padding: 32px 16px;
  font: 16px/1.6 -apple-system, "Segoe UI", "Noto Sans", Helvetica, Arial, sans-serif;
}
.markdown-body { max-width: 860px; margin: 0 auto; overflow-wrap: break-word; }
h1, h2, h3, h4, h5, h6 { margin: 1.5em 0 .6em; line-height: 1.25; font-weight: 600; }
h1 { font-size: 2em; padding-bottom: .3em; border-bottom: 1px solid var(--border); }
h2 { font-size: 1.5em; padding-bottom: .3em; border-bottom: 1px solid var(--border); }
h3 { font-size: 1.25em; } h4 { font-size: 1em; }
h5 { font-size: .875em; } h6 { font-size: .85em; color: var(--muted); }
.markdown-body > :first-child { margin-top: 0; }
p, ul, ol, blockquote, pre, table { margin: 0 0 16px; }
a { color: var(--link); text-decoration: none; }
a:hover { text-decoration: underline; }
code, pre {
  font-family: "JetBrains Mono", "Fira Code", "DejaVu Sans Mono", Menlo, Consolas, monospace;
  font-size: 85%;
}
code { background: var(--code-bg); padding: .2em .4em; border-radius: 6px; }
pre {
  background: var(--pre-bg); color: var(--pre-fg); padding: 16px;
  border-radius: 6px; overflow: auto; line-height: 1.45;
}
pre code { background: none; padding: 0; font-size: 100%; color: inherit; }
blockquote { margin-left: 0; padding: 0 1em; color: var(--muted); border-left: .25em solid var(--border); }
ul, ol { padding-left: 2em; }
li + li { margin-top: .25em; }
ul.task-list { list-style: none; padding-left: 1.2em; }
ul.task-list input { margin: 0 .3em 0 -1.2em; vertical-align: middle; }
hr { height: 2px; border: 0; background: var(--border); margin: 24px 0; }
table { border-collapse: collapse; display: block; max-width: 100%; overflow: auto; }
th, td { border: 1px solid var(--border); padding: 6px 13px; }
th { font-weight: 600; }
tr:nth-child(2n) td { background: var(--row); }
img { max-width: 100%; }
del { color: var(--muted); }
}
}

# --- painel de pré-visualização ----------------------------------------------
# Fica à direita do editor/saída (painel .md de .hp) quando a aba ativa é
# Markdown e Exibir > Pré-visualização do Markdown está ligado. É redesenhado
# ao editar (com atraso) e acompanha a rolagem do editor; duplo clique leva
# o editor à linha correspondente.

namespace eval qc {
    variable MD
    array set MD {after "" sync 0 lines {} fonts {} links 0 shown 0}
    # cores da pré-visualização
    array set C {
        mdfg #c9d1d9 mdhead #e6e6e6 mdmuted #8b949e mdlink #589df6
        mdcode #e0a96d mdcodebg #3a3d41 mdprebg #1e1f22 mdrule #4a4d50
        mdquotebg #303235 mdthbg #35383b
    }
}

# Painel de pré-visualização f (com o texto em f.t) da janela cujo editor
# fica em host (.pw.ed na principal).
proc qc::buildPreview {f host} {
    variable C
    variable MD
    ttk::frame $f
    ttk::frame $f.head -style Head.TFrame
    ttk::label $f.head.l -text "Pré-visualização" -style Head.TLabel -anchor w
    ttk::button $f.head.x -text ✕ -style Head.TButton -takefocus 0 \
        -command {set ::qc::cfg(mdpreview) 0; qc::mdApply}
    ttk::button $f.head.b -text "Navegador" -style Head.TButton -takefocus 0 \
        -command [list qc::mdAct $host qc::mdBrowser]
    ttk::button $f.head.e -text "Exportar HTML…" -style Head.TButton -takefocus 0 \
        -command [list qc::mdAct $host qc::mdExport]
    ttk::button $f.head.f -text "🔍" -style Head.TButton -takefocus 0 \
        -command [list qc::mdFindShow $f]
    pack $f.head.x -side right
    # só a da janela principal pode ir para uma janela própria (e voltar)
    if {$host eq ".pw.ed"} {
        set sep [expr {$f eq ".mdw.p"}]
        ttk::button $f.head.s -text [expr {$sep ? "⇲ Acoplar" : "⇱ Janela"}] \
            -style Head.TButton -takefocus 0 -command [list qc::mdSepSet [expr {!$sep}]]
        pack $f.head.s -side right
    }
    pack $f.head.b $f.head.e $f.head.f -side right
    pack $f.head.l -side left -fill x -expand 1
    set w [text $f.t -background $C(edbg) -foreground $C(mdfg) -wrap word \
        -font [mdFont body] -bd 0 -highlightthickness 0 -padx 18 -pady 12 \
        -cursor arrow -insertwidth 0 -selectbackground $C(sel) \
        -selectforeground {} -inactiveselectbackground $C(sel) \
        -spacing1 1 -spacing3 1 -yscrollcommand [list $f.sy set]]
    ttk::scrollbar $f.sy -orient vertical -command [list $w yview]
    grid $f.head - -sticky ew
    grid $w $f.sy -sticky nsew
    grid columnconfigure $f 0 -weight 1
    grid rowconfigure $f 1 -weight 1
    mdFindBar $f
    set MD(H,$w) $host
    set MD(L,$w) {}
    set MD(R,$w) {}
    set MD(D,$w) [pwd]
    bind $w <Destroy> [list array unset ::qc::MD *,$w]
    # só leitura, mas com seleção e cópia
    bindtags $w [list $w QcKeys QcMdView Text [winfo toplevel $w] all]
    bind QcMdView <KeyPress> {
        if {"%K" ni {Up Down Left Right Prior Next Home End}} break
    }
    # copiar passa (o <KeyPress> acima barraria o Ctrl+C da classe Text)
    foreach ev {<Control-c> <Control-C> <Control-Insert>} {
        bind QcMdView $ev {tk_textCopy %W; break}
    }
    foreach ev {<<Cut>> <<Paste>> <<Clear>> <<Undo>> <<Redo>> <BackSpace> <Delete> <Return>} {
        bind QcMdView $ev break
    }
    bind $w <Double-1> {qc::mdGotoSource %W %x %y; break}
    # desabilitado, o text não pega o foco sozinho; com foco, Ctrl+F busca aqui
    bind $w <1> {focus %W}
    bind $w <Control-f> [list qc::mdFindShow $f]
    bind $w <F3> [list qc::mdFindNext $f 1]
    bind $w <Shift-F3> [list qc::mdFindNext $f 0]
    bind $w <Escape> [list qc::mdFindHide $f]
    foreach ev {<Control-f> <F3> <Shift-F3> <Escape>} {bind $w $ev +break}
    bind $w <Configure> [list qc::mdRules $w]
    bind $w <Control-MouseWheel> {qc::zoom [expr {%D > 0 ? 1 : -1}]; break}

    $w tag configure p -spacing3 10
    $w tag configure tight -spacing3 3
    $w tag configure head -foreground $C(mdhead) -spacing1 14 -spacing3 8
    $w tag configure quote -foreground $C(mdmuted) -background $C(mdquotebg)
    $w tag configure icode -foreground $C(mdcode) -background $C(mdcodebg)
    $w tag configure pre -background $C(mdprebg) -foreground $C(edfg) \
        -font [mdFont mono] -wrap char -spacing1 0 -spacing3 0 -lmargin1 12 -lmargin2 12 -rmargin 12
    $w tag configure prepad -background $C(mdprebg) -font [list [mdFamily] 4] \
        -spacing1 0 -spacing3 0
    $w tag configure del -overstrike 1 -foreground $C(mdmuted)
    $w tag configure link -foreground $C(mdlink) -underline 1
    $w tag configure muted -foreground $C(mdmuted)
    $w tag configure htmlblk -foreground $C(mdmuted) -font [mdFont mono]
    $w tag configure th -background $C(mdthbg)
    $w tag configure bullet -foreground $C(mdmuted)
    $w tag configure gap -spacing3 6
    $w tag configure sgap -font [list [mdFamily] 5] -spacing1 0 -spacing3 0
    $w tag bind link <Enter> [list $w configure -cursor hand2]
    $w tag bind link <Leave> [list $w configure -cursor arrow]
    foreach t {keyword defname type string comment number var interp option
               annot brace directive builtin constant symbol} {
        lassign [dict get $::qc::S $t] color st
        set opts [list -foreground $color]
        switch -- $st {
            B {lappend opts -font [mdFont mono 1 0]}
            I {lappend opts -font [mdFont mono 0 1]}
        }
        $w tag configure syn_$t {*}$opts
    }
    $w tag configure mdfound -background $C(found)
    $w tag configure mdcur -background #8a6d1f -foreground #ffffff
    $w tag raise sel
}

# --- busca na pré-visualização ----------------------------------------------
# Barra (oculta) na linha 2 do painel f; estado em mdF(f,...).

proc qc::mdFindBar {f} {
    variable mdF
    set b $f.find
    ttk::frame $b -padding {4 3}
    set mdF($f,pat) ""
    set mdF($f,case) 0
    set mdF($f,info) ""
    set mdF($f,after) ""
    set mdF($f,on) 0
    set mdF($f,n) 0
    ttk::label $b.l -text "Localizar:"
    ttk::entry $b.pat -textvariable ::qc::mdF($f,pat) -width 26
    ttk::button $b.prev -text "▲" -width 3 -takefocus 0 -command [list qc::mdFindNext $f 0]
    ttk::button $b.next -text "▼" -width 3 -takefocus 0 -command [list qc::mdFindNext $f 1]
    ttk::checkbutton $b.case -text "Aa" -takefocus 0 -variable ::qc::mdF($f,case) \
        -command [list qc::mdFindMark $f 1]
    ttk::label $b.info -textvariable ::qc::mdF($f,info) -foreground #8a8a8a
    ttk::button $b.x -text "✕" -width 3 -style Tool.TButton -takefocus 0 \
        -command [list qc::mdFindHide $f]
    pack $b.l $b.pat $b.prev $b.next $b.case -side left -padx 2
    pack $b.info -side left -padx 8
    pack $b.x -side right
    set e $b.pat
    bindtags $e [list $e QcKeys TEntry [winfo toplevel $e] all]
    bind $e <Return> [list qc::mdFindNext $f 1]
    bind $e <Shift-Return> [list qc::mdFindNext $f 0]
    bind $e <F3> [list qc::mdFindNext $f 1]
    bind $e <Shift-F3> [list qc::mdFindNext $f 0]
    bind $e <Escape> [list qc::mdFindHide $f]
    bind $e <Control-f> [list $e selection range 0 end]
    bind $e <KeyRelease> [list qc::mdFindSched $f]
    foreach ev {<Return> <Shift-Return> <F3> <Shift-F3> <Escape> <Control-f>} {
        bind $e $ev +break
    }
    bind $b <Destroy> [list array unset ::qc::mdF $f,*]
}

proc qc::mdFindShow {f} {
    set t $f.t
    set e $f.find.pat
    if {!$::qc::mdF($f,on)} {grid $f.find - -sticky ew}
    set ::qc::mdF($f,on) 1
    set s [$t tag ranges sel]
    if {[llength $s]} {
        set s [$t get {*}[lrange $s 0 1]]
        if {$s ne "" && [string first \n $s] < 0} {set ::qc::mdF($f,pat) $s}
    }
    focus $e
    $e selection range 0 end
    $e icursor end
    mdFindMark $f 1
}

proc qc::mdFindHide {f} {
    if {![winfo exists $f.find]} {return}
    grid remove $f.find
    set ::qc::mdF($f,on) 0
    $f.t tag remove mdfound 1.0 end
    $f.t tag remove mdcur 1.0 end
    focus $f.t
}

proc qc::mdFindSched {f} {
    variable mdF
    if {![info exists mdF($f,after)]} {return}
    after cancel $mdF($f,after)
    # tclint-disable-next-line command-args
    set mdF($f,after) [after 120 [list qc::mdFindMark $f 1]]
}

# Destaca todas as ocorrências; jump = vai para a primeira a partir da vista.
proc qc::mdFindMark {f {jump 0}} {
    variable mdF
    set t $f.t
    if {![winfo exists $t] || ![info exists mdF($f,pat)]} {return}
    $t tag remove mdfound 1.0 end
    $t tag remove mdcur 1.0 end
    $f.find.pat configure -style TEntry
    set mdF($f,info) ""
    set pat $mdF($f,pat)
    if {$pat eq "" || !$mdF($f,on)} {return}
    set o [expr {$mdF($f,case) ? {} : {-nocase}}]
    set cnt {}
    set hits [$t search {*}$o -all -count cnt -- $pat 1.0 end]
    set r {}
    foreach h $hits n $cnt {lappend r $h "$h +${n}c"}
    if {[llength $r]} {$t tag add mdfound {*}$r}
    $t tag raise mdfound
    $t tag raise mdcur
    $t tag raise sel
    set mdF($f,n) [llength $hits]
    if {![llength $hits]} {
        set mdF($f,info) "nenhuma"
        $f.find.pat configure -style NotFound.TEntry
        return
    }
    set mdF($f,info) "[llength $hits] ocorrência(s)"
    if {$jump} {
        $t mark set mdfpos "@0,0 -1c"
        mdFindNext $f 1
    }
}

proc qc::mdFindNext {f fwd} {
    variable mdF
    set t $f.t
    if {![winfo exists $t]} {return}
    if {!$mdF($f,on) || $mdF($f,pat) eq ""} {mdFindShow $f; return}
    set o [expr {$mdF($f,case) ? {} : {-nocase}}]
    if {[lsearch [$t mark names] mdfpos] < 0} {$t mark set mdfpos 1.0}
    set cur [$t tag ranges mdcur]
    if {$fwd} {
        set from [expr {[llength $cur] ? [lindex $cur 0] : "mdfpos"}]
        set i [$t search -forwards {*}$o -count n -- $mdF($f,pat) "$from +1c" end]
        if {$i eq ""} {set i [$t search -forwards {*}$o -count n -- $mdF($f,pat) 1.0 end]}
    } else {
        set from [expr {[llength $cur] ? [lindex $cur 0] : "mdfpos"}]
        set i [$t search -backwards {*}$o -count n -- $mdF($f,pat) $from 1.0]
        if {$i eq ""} {set i [$t search -backwards {*}$o -count n -- $mdF($f,pat) end 1.0]}
    }
    $t tag remove mdcur 1.0 end
    if {$i eq ""} {return}
    $t tag add mdcur $i "$i +${n}c"
    $t mark set mdfpos $i
    $t see $i
    # posição: quantas ocorrências começam até i
    set pos 0
    foreach {a b} [$t tag ranges mdfound] {
        if {[$t compare $a > $i]} break
        incr pos
    }
    set mdF($f,info) "$pos de $mdF($f,n)"
}

# Fonte da pré-visualização: kind = body | h1..h6 | mono; b/i = negrito/itálico.
proc qc::mdFont {kind {b 0} {i 0}} {
    variable MD
    set name QcMd_${kind}_$b$i
    if {$name ni [font names]} {
        if {$kind eq "mono"} {
            set fam [font actual QcMono -family]
        } else {
            set fam [mdFamily]
        }
        font create $name -family $fam
        dict set MD(fonts) $name [list $kind $b $i]
        mdFontSize $name
    }
    return $name
}

proc qc::mdFamily {} {
    variable MD
    if {[info exists MD(family)]} {return $MD(family)}
    set fams [font families]
    foreach f {"Noto Sans" "Inter" "Segoe UI" "Ubuntu" "Cantarell" "DejaVu Sans"
               "Liberation Sans" "Helvetica" "Arial"} {
        if {[lsearch -nocase -exact $fams $f] >= 0} {return [set MD(family) $f]}
    }
    return [set MD(family) [font actual TkDefaultFont -family]]
}

proc qc::mdFontSize {name} {
    variable MD
    lassign [dict get $MD(fonts) $name] kind b i
    set base [expr {$::qc::cfg(fontsize) + 1}]
    set scale [dict get {body 1.0 mono 0.92 h1 1.9 h2 1.55 h3 1.3 h4 1.12 h5 1.0 h6 0.92} $kind]
    if {$kind in {h1 h2 h3 h4 h5 h6}} {set b 1}
    font configure $name -size [expr {max(6, round($base * $scale))}] \
        -weight [expr {$b ? "bold" : "normal"}] -slant [expr {$i ? "italic" : "roman"}]
}

proc qc::mdZoom {} {
    variable MD
    foreach name [dict keys $MD(fonts)] {mdFontSize $name}
    foreach host [mdHosts] {
        if {[mdShown $host]} {mdRender $host}
    }
}

# Janelas com editor: a principal e as desacopladas.
proc qc::mdHosts {} {
    return [concat .pw.ed [floatTops]]
}

# Painel de pré-visualização da janela do editor host.
proc qc::mdPv {host} {
    if {$host eq ".pw.ed"} {return [expr {$::qc::cfg(mdsep) ? ".mdw.p" : ".md"}]}
    return [winfo parent $host].md
}

proc qc::mdShown {host} {
    return [expr {[mdPlace $host] ne ""}]
}

# Onde está o painel da janela host: "" (escondido), pane (ao lado do
# editor), over (no lugar do editor: só visualização) ou win (janela .mdw).
proc qc::mdPlace {host} {
    set f [mdPv $host]
    if {$f eq ".mdw.p"} {
        return [expr {[winfo exists .mdw] && [wm state .mdw] ne "withdrawn" ? "win" : ""}]
    }
    if {![winfo exists $f]} {return ""}
    if {[winfo manager $f] eq "grid"} {return over}
    set pw [expr {$host eq ".pw.ed" ? ".hp" : "[winfo parent $host].pw"}]
    return [expr {$f in [$pw panes] ? "pane" : ""}]
}

proc qc::edLang {e} {
    if {$e eq $::qc::ed} {return $::qc::lang}
    return $::qc::TB($e,lang)
}

# A janela host deve mostrar a pré-visualização (a aba dela é Markdown)?
proc qc::mdWant {host} {
    # o painel da divisão do editor não tem pré-visualização própria
    if {[isSplit $host] || [isEmbed $host]} {return 0}
    set e [hostEd $host]
    expr {$::qc::cfg(mdpreview) && $e ne "" && [winfo exists $e] && [edLang $e] eq "markdown"}
}

# Pré-visualização da aba ativa está à vista?
proc qc::mdVisible {} {
    if {$::qc::ed eq "" || ![winfo exists $::qc::ed]} {return 0}
    return [mdWant [winfo parent $::qc::ed]]
}

# Aba de onde veio o que o painel de texto w mostra (a janela própria pode
# estar mostrando um arquivo que não é o da aba ativa).
proc qc::mdSrcEd {w} {
    variable MD
    if {[info exists MD(E,$w)] && [winfo exists $MD(E,$w)]} {return $MD(E,$w)}
    return [hostEd $MD(H,$w)]
}

# Botões do painel: agem sobre a aba daquela janela.
proc qc::mdAct {host cmd} {
    set e [mdSrcEd [mdPv $host].t]
    if {$e ne "" && [winfo exists $e]} {activateTab $e}
    $cmd
}

# Divisor editor | pré-visualização.
proc qc::mdSash {host} {
    variable cfg
    if {$host eq ".pw.ed"} {
        set pw .hp
    } else {
        set pw [winfo parent $host].pw
    }
    set k [expr {[llength [$pw panes]] - 2}]
    if {$k < 0} {return}
    set wd [winfo width $pw]
    if {$host eq ".pw.ed"} {
        set w [expr {$cfg(mdw) > 100 ? $cfg(mdw) : $wd * 45 / 100}]
    } else {
        set w [expr {$wd / 2}]
    }
    catch {$pw sashpos $k [expr {max(200, $wd - $w)}]}
}

# Inclui/remove o painel da janela host; 1 se acabou de aparecer.
# cfg(mdonly): o painel cobre o editor (só visualização) em vez de ficar ao lado.
proc qc::mdPane {host want} {
    variable cfg
    set f [mdPv $host]
    set cur [mdPlace $host]
    if {$f eq ".mdw.p"} {return [mdWin $want [expr {$cur ne ""}]]}
    set pw [expr {$host eq ".pw.ed" ? ".hp" : "[winfo parent $host].pw"}]
    set to [expr {!$want ? "" : $cfg(mdonly) ? "over" : "pane"}]
    if {$to eq $cur} {return 0}
    switch -- $cur {
        pane {
            if {$host eq ".pw.ed"} {set cfg(mdw) [winfo width $f]}
            $pw forget $f
        }
        over {grid forget $f}
    }
    switch -- $to {
        pane {
            $pw add $f -weight 1
            update idletasks
            if {[winfo ismapped $pw] && [winfo width $pw] > 1} {
                mdSash $host
            } else {
                # janela ainda sem tamanho (recém-criada): posiciona ao aparecer
                bind $pw <Configure> [list apply {{pw host} {
                    if {[winfo width $pw] > 1} {
                        bind $pw <Configure> {}
                        qc::mdSash $host
                    }
                }} $pw $host]
            }
        }
        over {
            # sobre o texto, a régua e as barras; abas e busca continuam
            set r [dict get [grid info $host.gut] -row]
            grid $f -in $host -row $r -column 0 -columnspan 3 -rowspan 2 -sticky nsew
            raise $f
        }
    }
    return [expr {$cur eq "" && $to ne ""}]
}

# Pré-visualização da janela principal numa janela própria (.mdw, com o
# painel em .mdw.p): mostra/esconde; 1 se acabou de aparecer.
proc qc::mdWin {want shown} {
    variable cfg
    variable C
    if {$want && !$shown} {
        if {![winfo exists .mdw]} {
            toplevel .mdw -background $C(ui)
            wm withdraw .mdw
            wm minsize .mdw 250 200
            if {[catch {wm geometry .mdw $cfg(mdgeom)}] || $cfg(mdgeom) eq ""} {
                set w [expr {max(400, [winfo width .] * 45 / 100)}]
                set h [expr {max(350, [winfo height .])}]
                wm geometry .mdw ${w}x$h+[expr {[winfo rootx .] + [winfo width .] - $w}]+[winfo rooty .]
            }
            buildPreview .mdw.p .pw.ed
            pack .mdw.p -fill both -expand 1
            foreach {seq cmd} $::qc::globalKeys {catch {bind .mdw $seq $cmd}}
            bind .mdw <Control-f> {qc::mdFindShow .mdw.p}
            bind .mdw <F3> {qc::mdFindNext .mdw.p 1}
            bind .mdw <Shift-F3> {qc::mdFindNext .mdw.p 0}
            # fechar a janela = desligar a pré-visualização
            wm protocol .mdw WM_DELETE_WINDOW {set ::qc::cfg(mdpreview) 0; qc::mdApply}
        }
        wm deiconify .mdw
        return 1
    } elseif {!$want && $shown} {
        set cfg(mdgeom) [wm geometry .mdw]
        wm withdraw .mdw
    }
    return 0
}

# Pré-visualização da janela principal em janela própria (1) ou como painel (0).
proc qc::mdSepSet {sep} {
    variable cfg
    set cfg(mdsep) [expr {!$sep}]
    set on [mdShown .pw.ed]
    if {$on} {mdPane .pw.ed 0}
    set cfg(mdsep) $sep
    if {$sep} {set cfg(mdonly) 0}
    mdModeBar
    if {$on} {
        mdApply
        # tclint-disable-next-line command-args
        after idle [list qc::mdRender .pw.ed]
    }
}

# Mostra/esconde os painéis conforme a aba de cada janela e a opção.
proc qc::mdApply {} {
    variable MD
    if {![winfo exists .md]} {return}
    set act [expr {$::qc::ed ne "" && [winfo exists $::qc::ed] ? [winfo parent $::qc::ed] : ""}]
    foreach host [mdHosts] {
        set want [mdWant $host]
        # a janela própria não some ao trocar de aba ou fechar o arquivo:
        # continua com o último Markdown até ser fechada
        if {$host eq ".pw.ed" && $::qc::cfg(mdsep) && $::qc::cfg(mdpreview)
                && [mdShown $host]} {set want 1}
        if {[mdPane $host $want] && $host ne $act} {
            # tclint-disable-next-line command-args
            after idle [list qc::mdRender $host]
        }
    }
    set MD(shown) [mdVisible]
    if {$MD(shown)} {
        after cancel $MD(after)
        set MD(after) [after idle qc::mdRender]
    }
    mdModeBar
    # só visualização: o editor fica coberto, então o foco vai para o painel
    if {$act ne "" && [mdPlace $act] eq "over"} {
        # tclint-disable-next-line command-args
        after idle [list qc::mdOverFocus $act]
    }
    catch {
        set m .mb.file
        set st [expr {$::qc::lang eq "markdown" ? "normal" : "disabled"}]
        $m entryconfigure "Exportar para HTML…" -state $st
        $m entryconfigure "Abrir no navegador" -state $st
    }
}

# Seletor Texto | Dividido | Visualização: reflete as opções e só aparece
# com uma aba Markdown ativa.
proc qc::mdModeBar {} {
    variable cfg
    set ::qc::mdMode [expr {!$cfg(mdpreview) ? "editor"
        : $cfg(mdonly) && !$cfg(mdsep) ? "preview" : "split"}]
    if {![winfo exists .tb.md]} {return}
    set on [expr {$::qc::lang eq "markdown"}]
    if {$on && ![winfo ismapped .tb.md] && [winfo manager .tb.md] eq ""} {
        pack .tb.md -side right -padx 4 -after .tb.lang
    } elseif {!$on && [winfo manager .tb.md] ne ""} {
        pack forget .tb.md
    }
}

proc qc::mdModeSet {{mode ""}} {
    variable cfg
    if {$mode eq ""} {set mode $::qc::mdMode}
    switch -- $mode {
        editor  {set cfg(mdpreview) 0}
        split   {set cfg(mdpreview) 1; set cfg(mdonly) 0}
        preview {
            set cfg(mdpreview) 1
            set cfg(mdonly) 1
            # só visualização é no lugar do editor: volta da janela própria
            if {$cfg(mdsep)} {mdSepSet 0}
        }
    }
    mdApply
    if {$mode ne "preview" && $::qc::ed ne "" && [winfo exists $::qc::ed]} {
        focus $::qc::ed
    }
}

proc qc::mdOverFocus {host} {
    if {![winfo exists $host] || [mdPlace $host] ne "over"} {return}
    set e [hostEd $host]
    set fw [focus]
    if {$fw eq "" || $fw eq $e} {focus [mdPv $host].t}
}

# Ctrl+Shift+M / Exibir > Pré-visualização do Markdown
proc qc::mdToggle {} {
    variable cfg
    # a janela própria aberta pode ser fechada de qualquer aba
    if {$cfg(mdsep) && $cfg(mdpreview) && [mdShown .pw.ed]} {
        set cfg(mdpreview) 0
        mdApply
        return
    }
    if {$::qc::lang ne "markdown"} {
        set ::qc::status "A pré-visualização é para arquivos Markdown"
        return
    }
    set cfg(mdpreview) [expr {!$cfg(mdpreview)}]
    mdApply
}

proc qc::mdSched {} {
    variable MD
    if {!$MD(shown)} {return}
    after cancel $MD(after)
    set MD(after) [after 250 qc::mdRender]
}

proc qc::mdRender {{host ""}} {
    variable MD
    if {$host eq ""} {
        if {$::qc::ed eq "" || ![winfo exists $::qc::ed]} {return}
        set host [winfo parent $::qc::ed]
    }
    if {![winfo exists $host] || ![mdWant $host]} {return}
    set ed [hostEd $host]
    set w [mdPv $host].t
    if {![winfo exists $w]} {return}
    set f [expr {$ed eq $::qc::ed ? $::qc::file : $::qc::TB($ed,file)}]
    set MD(E,$w) $ed
    if {$w eq ".mdw.p.t"} {
        wm title .mdw "Pré-visualização — [expr {$f ne "" ? [file tail $f] : "sem nome"}]"
    }
    set MD(lines) {}
    set MD(rules) {}
    set MD(dir) [expr {$f ne "" ? [file dirname $f] : [pwd]}]
    $w configure -state normal
    $w delete 1.0 end
    foreach m [$w mark names] {
        if {[string match {src[0-9]*} $m] || [string match anchor:* $m]} {$w mark unset $m}
    }
    foreach t [$w tag names] {
        if {[regexp {^(?:lnk|mg|tb)[0-9]} $t]} {$w tag delete $t}
    }
    foreach c [winfo children $w] {destroy $c}
    set MD(links) 0
    if {[catch {
        set blocks [md::parse [$ed get 1.0 end-1c]]
        mdBlocks $w $blocks [dict create ind 0 tight 0 quote 0 bullet "" level 0]
    } err]} {
        $w insert end "Erro ao interpretar o Markdown:\n$::errorInfo" muted
    }
    # sem linha em branco sobrando no fim
    while {[$w get "end-2c"] eq "\n" && [$w compare end-2c > 1.0]} {$w delete end-2c}
    $w configure -state disabled
    set MD(L,$w) $MD(lines)
    set MD(R,$w) $MD(rules)
    set MD(D,$w) $MD(dir)
    mdRules $w
    mdSyncNow $host
    # busca aberta: refaz os destaques no texto novo, sem pular
    if {[info exists ::qc::mdF([winfo parent $w],on)] && $::qc::mdF([winfo parent $w],on)} {
        mdFindMark [winfo parent $w]
    }
}

# Tag de margens (criada sob demanda).
proc qc::mdMargin {w l1 l2} {
    set t mg$l1,$l2
    if {$t ni [$w tag names]} {
        $w tag configure $t -lmargin1 $l1 -lmargin2 $l2
        $w tag lower $t
    }
    return $t
}

# Marca a linha do fonte no ponto atual (sincronização da rolagem).
proc qc::mdMark {w line} {
    variable MD
    if {[llength $MD(lines)] && [lindex $MD(lines) end] >= $line} {return}
    $w mark set src$line end-1c
    $w mark gravity src$line left
    lappend MD(lines) $line
}

proc qc::mdBlocks {w blocks ctx} {
    set step 24
    foreach b $blocks {
        set ind [dict get $ctx ind]
        set tight [dict get $ctx tight]
        set bullet [dict get $ctx bullet]
        dict set ctx bullet ""
        mdMark $w [lindex $b 1]
        set s [$w index end-1c]
        set extra {}
        if {[dict get $ctx quote]} {lappend extra quote}
        # marcador de item de lista: na primeira linha do primeiro bloco
        set l1 $ind
        if {$bullet ne ""} {
            set l1 [expr {$ind - $step}]
            if {[lindex $b 0] in {p h}} {
                $w insert end $bullet [list bullet {*}$extra]
            } else {
                $w insert end "$bullet\n" [list bullet {*}$extra]
                $w tag add [mdMargin $w $l1 $ind] $s end-1c
                set s [$w index end-1c]
                set l1 $ind
            }
        }
        set mg [mdMargin $w $l1 $ind]
        switch -- [lindex $b 0] {
            h {
                lassign $b - - lv inl id
                $w mark set anchor:$id end-1c
                $w mark gravity anchor:$id left
                mdInl $w $inl [dict create kind h$lv b 1 i 0 tags [list head {*}$extra]]
                $w insert end \n $extra
                $w tag add $mg $s end-1c
                if {$lv <= 2} {mdRule $w $ind}
            }
            p {
                mdInl $w [lindex $b 2] [dict create kind body b 0 i 0 tags $extra]
                $w insert end \n $extra
                $w tag add $mg $s end-1c
                $w tag add [expr {$tight ? "tight" : "p"}] $s end-1c
            }
            code {
                lassign $b - - lang text
                set id [md::langId $lang]
                set c0 [$w index end-1c]
                $w insert end " \n" prepad
                set cs [$w index end-1c]
                $w insert end $text\n [list pre {*}$extra]
                foreach r [md::hlCode $id $text] {
                    lassign $r tag a z
                    $w tag add syn_$tag "$cs +$a chars" "$cs +$z chars"
                }
                $w insert end " \n" prepad
                set t pre$ind
                if {$t ni [$w tag names]} {
                    $w tag configure $t -lmargin1 [expr {$ind + 12}] -lmargin2 [expr {$ind + 12}]
                }
                $w tag add $t $c0 end-1c
                $w tag add $mg $c0 end-1c
                $w insert end \n gap
            }
            quote {
                set sub $ctx
                dict set sub ind [expr {$ind + 16}]
                dict incr sub quote
                dict set sub tight 0
                mdBlocks $w [lindex $b 2] $sub
                $w insert end \n sgap
            }
            hr {
                mdRule $w $ind
            }
            html {
                $w insert end [lindex $b 2]\n [list htmlblk {*}$extra]
                $w tag add $mg $s end-1c
                $w insert end \n gap
            }
            list {
                lassign $b - - ordered start tgt items
                set lvl [dict get $ctx level]
                set n $start
                foreach it $items {
                    lassign $it task sub
                    if {$task ne ""} {
                        set mk [expr {$task ? "☑" : "☐"}]
                    } elseif {$ordered} {
                        set mk "$n."
                    } else {
                        set mk [lindex {• ◦ ▪} [expr {$lvl % 3}]]
                    }
                    incr n
                    set c $ctx
                    dict set c ind [expr {$ind + $step}]
                    dict set c tight $tgt
                    dict set c level [expr {$lvl + 1}]
                    dict set c bullet "$mk\t"
                    set tb tb[expr {$ind + $step}]
                    if {$tb ni [$w tag names]} {
                        $w tag configure $tb -tabs [list [expr {$ind + $step}]]
                    }
                    set s2 [$w index end-1c]
                    if {![llength $sub]} {
                        $w insert end "$mk\n" bullet
                        $w tag add [mdMargin $w $ind $ind] $s2 end-1c
                    } else {
                        mdBlocks $w $sub $c
                    }
                    $w tag add $tb $s2 end-1c
                }
                if {$tgt && $lvl == 0} {$w insert end \n gap}
            }
            table {
                mdTable $w $b $ind $extra
            }
        }
    }
}

# Linha horizontal: um frame embutido que acompanha a largura do texto.
proc qc::mdRule {w ind} {
    variable MD
    variable C
    set f $w.r[llength $MD(rules)]
    frame $f -height 1 -background $C(mdrule) -bd 0 -highlightthickness 0
    set s [$w index end-1c]
    $w window create end -window $f -align center
    $w insert end \n
    $w tag add [mdMargin $w $ind $ind] $s end-1c
    $w tag add gap $s end-1c
    lappend MD(rules) [list $f $ind]
}

proc qc::mdRules {w} {
    variable MD
    if {![winfo exists $w] || ![info exists MD(R,$w)]} {return}
    set full [expr {[winfo width $w] - 2 * [$w cget -padx] - 6}]
    foreach r $MD(R,$w) {
        lassign $r f ind
        if {[winfo exists $f]} {$f configure -width [expr {max(10, $full - $ind)}]}
    }
}

# Tabela: colunas alinhadas com paradas de tabulação.
proc qc::mdTable {w b ind extra} {
    lassign $b - - aligns head rows
    set nc [llength $head]
    set fb [mdFont body]
    set fh [mdFont body 1]
    set gap 22
    for {set c 0} {$c < $nc} {incr c} {
        set wd [font measure $fh [md::plain [lindex $head $c]]]
        foreach r $rows {
            set wd [expr {max($wd, [font measure $fb [md::plain [lindex $r $c]]])}]
        }
        lappend widths [expr {$wd + $gap}]
    }
    set tabs {}
    set x [expr {$ind + 8}]
    foreach wd $widths a $aligns {
        switch -- $a {
            center {lappend tabs [expr {$x + $wd / 2}] center}
            right {lappend tabs [expr {$x + $wd - $gap}] right}
            default {lappend tabs $x left}
        }
        incr x $wd
    }
    set t tb[incr ::qc::MD(links)]x
    $w tag configure $t -tabs $tabs -lmargin1 $ind -lmargin2 $ind -spacing1 3 -spacing3 3
    set s [$w index end-1c]
    foreach cell $head {
        $w insert end \t $extra
        mdInl $w $cell [dict create kind body b 1 i 0 tags $extra]
    }
    $w insert end \n
    $w tag add th $s end-1c
    foreach r $rows {
        foreach cell $r {
            $w insert end \t $extra
            mdInl $w $cell [dict create kind body b 0 i 0 tags $extra]
        }
        $w insert end \n
    }
    $w tag add $t $s end-1c
    $w insert end \n gap
}

# Inlines; st: kind (fonte), b, i, tags (tags extras).
proc qc::mdInl {w nodes st} {
    variable MD
    variable C
    foreach nd $nodes {
        set kind [dict get $st kind]
        set font [mdFont $kind [dict get $st b] [dict get $st i]]
        set tags [list $font {*}[dict get $st tags]]
        if {$font ni [$w tag names]} {$w tag configure $font -font $font}
        switch -- [lindex $nd 0] {
            t {$w insert end [string map {\n " "} [lindex $nd 1]] $tags}
            br {$w insert end \n $tags}
            code {
                set mf [mdFont mono [dict get $st b] [dict get $st i]]
                if {$mf ni [$w tag names]} {$w tag configure $mf -font $mf}
                $w insert end [lindex $nd 1] [list $mf icode {*}[dict get $st tags]]
            }
            em {mdInl $w [lrange $nd 1 end] [dict replace $st i 1]}
            strong {mdInl $w [lrange $nd 1 end] [dict replace $st b 1]}
            del {mdInl $w [lrange $nd 1 end] [dict replace $st tags [list del {*}[dict get $st tags]]]}
            html {$w insert end [lindex $nd 1] [list {*}$tags muted]}
            link {
                lassign $nd - href title
                set lt lnk[incr MD(links)]
                $w tag bind $lt <1> [list qc::mdOpenLink $href $w]
                $w tag bind $lt <Enter> [list set ::qc::status $href]
                set inner [lrange $nd 3 end]
                if {![llength $inner]} {set inner [list [list t $href]]}
                mdInl $w $inner [dict replace $st tags [list link $lt {*}[dict get $st tags]]]
            }
            img {
                lassign $nd - src alt
                set img [mdImage $src]
                if {$img ne ""} {
                    $w image create end -image $img -padx 2 -pady 4
                } else {
                    $w insert end "\[🖼 [expr {$alt ne "" ? $alt : [file tail $src]}]\]" [list {*}$tags muted]
                }
            }
        }
    }
}

# Imagem local (PNG/GIF/SVG...) reduzida para caber; "" se não der.
proc qc::mdImage {src} {
    variable MD
    if {[regexp {^[a-z]+://} $src] && ![string match file://* $src]} {return ""}
    set p [regsub {^file://} $src ""]
    set p [regsub {[?#].*$} $p ""]
    if {[file pathtype $p] ne "absolute"} {set p [file join $MD(dir) $p]}
    if {![file isfile $p]} {return ""}
    set key img,[file normalize $p]
    set mt [file mtime $p]
    if {[info exists MD($key)] && [lindex $MD($key) 0] == $mt} {return [lindex $MD($key) 1]}
    if {[catch {image create photo -file $p} img]} {return ""}
    set maxw 700
    set wd [image width $img]
    if {$wd > $maxw} {
        set k [expr {int(ceil($wd / double($maxw)))}]
        set small [image create photo]
        $small copy $img -subsample $k $k
        image delete $img
        set img $small
    }
    if {[info exists MD($key)]} {catch {image delete [lindex $MD($key) 1]}}
    set MD($key) [list $mt $img]
    return $img
}

proc qc::mdOpenLink {href {w .md.t}} {
    variable MD
    if {[string match #* $href]} {
        set id [string range $href 1 end]
        if {"anchor:$id" in [$w mark names]} {$w yview anchor:$id}
        return
    }
    if {[regexp {^(?:https?|ftp|mailto|file):} $href]} {
        mdOpenExternal $href
        return
    }
    set p [regsub {#.*$} $href ""]
    if {[file pathtype $p] ne "absolute"} {set p [file join $MD(D,$w) $p]}
    if {![file exists $p]} {
        set ::qc::status "Não encontrado: $p"
        return
    }
    set ext [string tolower [file extension $p]]
    if {[file isfile $p] && ([langForFileAny $p] ne "" || $ext in {.txt ""})} {
        openFile $p 1
    } else {
        mdOpenExternal $p
    }
}

proc qc::mdOpenExternal {target} {
    switch -- $::tcl_platform(os) {
        Darwin {set cmd [list open $target]}
        default {
            if {$::tcl_platform(platform) eq "windows"} {
                set cmd [list cmd /c start "" $target]
            } else {
                set cmd [list xdg-open $target]
            }
        }
    }
    if {[catch {exec {*}$cmd >/dev/null 2>@1 &} err]} {
        set ::qc::status "Não foi possível abrir: $err"
    } else {
        set ::qc::status "Abrindo: $target"
    }
}

# Rolagem do editor -> pré-visualização (interpola entre os blocos).
proc qc::mdSync {{host ""}} {
    variable MD
    if {$host eq ""} {set host [winfo parent $::qc::ed]}
    if {[info exists MD(sync,$host)] || ![mdShown $host]} {return}
    set MD(sync,$host) 1
    # tclint-disable-next-line command-args
    after idle [list qc::mdSyncNow $host]
}

proc qc::mdSyncNow {{host ""}} {
    variable MD
    if {$host eq ""} {set host [winfo parent $::qc::ed]}
    unset -nocomplain MD(sync,$host)
    if {![winfo exists $host] || ![mdShown $host]} {return}
    set ed [hostEd $host]
    set w [mdPv $host].t
    # janela própria mostrando outro arquivo (a aba ativa não é Markdown)
    if {[info exists MD(E,$w)] && $MD(E,$w) ne $ed} {return}
    if {![winfo exists $ed] || ![llength $MD(L,$w)]} {return}
    set lines $MD(L,$w)
    lassign [$ed yview] top bot
    if {$top <= 0} {$w yview moveto 0; return}
    if {$bot >= 1} {$w yview moveto 1; return}
    set T [lindex [split [$ed index @0,0] .] 0]
    set k [lsearch -bisect -integer $lines $T]
    if {$k < 0} {$w yview moveto 0; return}
    set l0 [lindex $lines $k]
    if {[catch {
        set y0 [$w count -ypixels 1.0 src$l0]
        if {$k + 1 < [llength $lines]} {
            set l1 [lindex $lines $k+1]
            set y1 [$w count -ypixels 1.0 src$l1]
        } else {
            set l1 [lindex [split [$ed index end] .] 0]
            set y1 [$w count -ypixels 1.0 end]
        }
        set f [expr {$l1 > $l0 ? ($T - $l0) / double($l1 - $l0) : 0}]
        set y [expr {$y0 + $f * ($y1 - $y0)}]
        set total [$w count -ypixels 1.0 end]
        if {$total > 0} {$w yview moveto [expr {$y / double($total)}]}
    }]} {
        catch {$w yview src$l0}
    }
}

# Duplo clique na pré-visualização: leva o editor à linha do bloco.
proc qc::mdGotoSource {w x y} {
    set e [mdSrcEd $w]
    if {$e eq "" || ![winfo exists $e]} {return}
    # só visualização: volta a dividir para ver o editor
    if {[mdPlace $::qc::MD(H,$w)] eq "over"} {
        set ::qc::cfg(mdonly) 0
        mdApply
    }
    activateTab $e
    set idx [$w index @$x,$y]
    set m [$w mark previous "$idx +1c"]
    while {$m ne "" && ![regexp {^src([0-9]+)$} $m -> line]} {
        set m [$w mark previous $m]
    }
    if {$m eq ""} {set line 1}
    gotoLine $line
    focus $::qc::ed
}

# --- exportação ------------------------------------------------------------

proc qc::mdHtmlTitle {} {
    variable file
    return [expr {$file ne "" ? [file rootname [file tail $file]] : ""}]
}

proc qc::mdExport {} {
    variable file
    variable cfg
    if {$::qc::lang ne "markdown"} {
        set ::qc::status "Exportar para HTML é para arquivos Markdown"
        return
    }
    set opts [list -parent . -title "Exportar para HTML" -defaultextension .html \
        -filetypes {{HTML {.html .htm}} {"Todos os arquivos" *}}]
    if {$file ne ""} {
        lappend opts -initialdir [file dirname $file] \
            -initialfile [file rootname [file tail $file]].html
    } elseif {$cfg(lastdir) ne "" && [file isdirectory $cfg(lastdir)]} {
        lappend opts -initialdir $cfg(lastdir)
    }
    set path [tk_getSaveFile {*}$opts]
    if {$path eq ""} {return}
    # caminhos relativos (imagens, links) continuam valendo se o HTML for
    # gravado em outra pasta
    set base ""
    if {$file ne "" && [file normalize [file dirname $path]] ne [file dirname $file]} {
        set base [file dirname $file]
    }
    set html [md::toHtml [$::qc::ed get 1.0 end-1c] "" $base]
    if {[catch {writeFile $path $html} err]} {
        tk_messageBox -parent . -icon error -title qconsole \
            -message "Não foi possível exportar." -detail $err
        return
    }
    set ::qc::status "Exportado: $path"
}

# Abre o documento no navegador (HTML temporário).
proc qc::mdBrowser {} {
    variable file
    if {$::qc::lang ne "markdown"} {
        set ::qc::status "Abrir no navegador é para arquivos Markdown"
        return
    }
    set base [expr {$file ne "" ? [file dirname $file] : [pwd]}]
    set name [expr {$file ne "" ? [file rootname [file tail $file]] : "sem-titulo"}]
    set path [file join [tmpDir] $name.html]
    if {[catch {
        writeFile $path [md::toHtml [$::qc::ed get 1.0 end-1c] "" $base]
    } err]} {
        set ::qc::status "Não foi possível gerar o HTML: $err"
        return
    }
    mdOpenExternal $path
}

# ===========================================================================
# Linguagens embutidas
# ===========================================================================

# --- Tcl -------------------------------------------------------------------

qc::language tcl {
    name     Tcl/Tk
    ext      {.tcl .tk .tm .test}
    comment  #
    indent   4
    indentAfter {[\{\[]\s*$}
    dedentChars "\}"
    autoPairs {() [] \{\} \"\"}
    rainbow  1
    quoteAtWordStart 1
    tokens {
        comment {(?:^|;)[ \t]*(#[^\n]*)}
        escape  {\\.}
        string  {"(?:[^"\\]|\\.)*"?}
        var     {\$(?:\{[^\}\n]*\}|(?:::)?[A-Za-z0-9_]+(?:::[A-Za-z0-9_]+)*(?:\([^)\n]*\))?)}
        number  {\m(?:0[xX][0-9a-fA-F]+|[0-9]+(?:\.[0-9]+)?(?:[eE][-+]?[0-9]+)?)\M}
        option  {[ \t](-[A-Za-z][-A-Za-z0-9_]*)}
        word    {(?:::)?[A-Za-z_][A-Za-z0-9_]*(?:::[A-Za-z0-9_]+)*}
        brace   {[][{}]}
    }
    defWords {proc method}
    styles   { builtin {#ffc66d {}} }
    runners {
        {name tclsh label tclsh exe {tclsh9.0 tclsh8.6 tclsh} args {%O %W %F %A}
         wrapperExt .tcl versionStdin {puts [info patchlevel]}
         versionRe {([0-9]+\.[0-9]+[.0-9a-z]*)} optsHint "(opções do tclsh)"}
    }
    errPatterns {{\(file "%F" line ([0-9]+)\)}}
    linters {
        {name tclint label tclint exe {tclint} args {%C %F}
         config {tclint.toml .tclint} configArg {-c %P}
         errPatterns {{%F:([0-9]+):([0-9]+):}} tag warn errRe {syntax error}}
    }
    formatters {
        {name tclfmt label tclfmt exe {tclfmt} args {%C %F} output stdout
         config {tclint.toml .tclint} configArg {-c %P}
         errPatterns {{%F:([0-9]+):([0-9]+):}}}
    }
}

# Wrapper: executa o script, devolve o resultado e o errorInfo por um
# protocolo simples no stderr (\x01R / \x01E) e mantém janelas Tk abertas.
dict set qc::L(tcl) runners [list [dict replace [lindex [qc::lget runners tcl] 0] wrapper {
    set ::__qc_file [lindex $argv 0]
    set argv [lrange $argv 1 end]
    set argc [llength $argv]
    set argv0 $::__qc_file
    fconfigure stdout -buffering none -encoding utf-8
    fconfigure stderr -encoding utf-8
    set ::__qc_code [catch {uplevel #0 [list source -encoding utf-8 $::__qc_file]} ::__qc_res ::__qc_opts]
    if {$::__qc_code == 1} {
        set ei [dict get $::__qc_opts -errorinfo]
        set k [string last "(file \"$::__qc_file\" line" $ei]
        if {$k >= 0} {
            set e [string first "\n" $ei $k]
            if {$e > 0} { set ei [string range $ei 0 $e-1] }
        }
        puts stderr "\x01E[string map {\n \x02} $ei]"
        exit 1
    }
    if {$::__qc_res ne ""} {
        puts stderr "\x01R[string map {\n \x02} $::__qc_res]"
    }
    if {[info commands ::tk] ne "" && [winfo exists .]} { tkwait window . }
    exit 0
}]]

proc qc::lang::tcl::init {} {
    set i [interp create]
    set cmds [$i eval {info commands}]
    interp delete $i
    lappend cmds oo::class oo::define oo::objdefine oo::object oo::copy self next \
        my method constructor destructor msgcat::mc else elseif then finally on trap
    set tk {
        button canvas checkbutton entry frame label labelframe listbox menu
        menubutton message panedwindow radiobutton scale scrollbar spinbox text
        toplevel bind bindtags bell clipboard destroy event focus font grab grid
        image lower option pack place raise selection send tk tkwait winfo wm
        tk_messageBox tk_getOpenFile tk_getSaveFile tk_chooseColor
        tk_chooseDirectory tk_popup tk_setPalette tk_dialog ttk::button
        ttk::checkbutton ttk::combobox ttk::entry ttk::frame ttk::label
        ttk::labelframe ttk::menubutton ttk::notebook ttk::panedwindow
        ttk::progressbar ttk::radiobutton ttk::scale ttk::scrollbar
        ttk::separator ttk::sizegrip ttk::spinbox ttk::treeview ttk::style
    }
    dict set ::qc::L(tcl) words [dict create keyword $cmds builtin $tk]
}

# Comandos só são destacados em posição de comando.
# Bibliotecas: pastas de "info library", do Tk e do auto_path.
proc qc::lang::tcl::apiSources {} {
    set out {}
    set cands [list [info library]]
    if {[info exists ::tk_library]} {lappend cands $::tk_library}
    lappend cands {*}$::auto_path
    foreach d $cands {
        set d [file normalize $d]
        if {[file isdirectory $d] && $d ni $out} {lappend out $d}
    }
    # pastas dentro de outras da lista seriam lidas duas vezes
    lmap d $out {
        foreach o $out {
            if {$o ne $d && [string first $o/ $d] == 0} {set d ""; break}
        }
        if {$d eq ""} {continue}
        set d
    }
}

# Nome completo de um proc de biblioteca: o qualificado como escrito ou,
# se indentado, prefixado pelo "namespace eval" que o envolve. "" = proc
# dentro de outra construção (descartado).
proc qc::lang::tcl::defQual {lines L name} {
    set name [regsub {^::} $name {}]
    if {[string first :: $name] >= 0} {return $name}
    regexp {^[ \t]*} [lindex $lines $L] ind
    set n [string length $ind]
    if {$n == 0} {return $name}
    for {set k [expr {$L - 1}]} {$k >= 0} {incr k -1} {
        set l [lindex $lines $k]
        if {
            [regexp {^([ \t]*)namespace[ \t]+eval[ \t]+([^ \t\{]+)} $l -> i2 ns]
            && [string length $i2] < $n
        } {
            set ns [regsub {^::} $ns {}]
            return [expr {$ns eq "" ? $name : "${ns}::$name"}]
        }
        if {[regexp {^[^ \t#\}]} $l]} {return ""}
    }
    return ""
}

proc qc::lang::tcl::wordTag {word tag txt a} {
    if {$tag eq ""} {return ""}
    if {$word in {else elseif then finally on trap}} {return keyword}
    set p [expr {$a - 1}]
    while {$p >= 0 && [string index $txt $p] in {" " "\t"}} {incr p -1}
    if {$p >= 0 && [string index $txt $p] ni [list \n \; \[ \{]} {return ""}
    return $tag
}

proc qc::lang::tcl::stderrLine {line} {
    switch -glob -- $line {
        "\x01R*" {return [list result "Resultado: [string map {\x02 \n} [string range $line 2 end]]"]}
        "\x01E*" {
            set out {}
            foreach l [split [string range $line 2 end] \x02] {lappend out stderr $l}
            return $out
        }
    }
    return -
}

# tclsh da mesma instalação do wish, se houver.
proc qc::lang::tcl::findExe {rn} {
    set exe [info nameofexecutable]
    if {[string match -nocase tclsh* [file tail $exe]]} {return [list $exe]}
    set dir [file dirname $exe]
    set v [info tclversion]
    foreach n [list tclsh$v tclsh[string map {. ""} $v] tclsh] {
        foreach c [list [file join $dir $n] [file join $dir $n.exe]] {
            if {[file isfile $c] && [file executable $c]} {return [list $c]}
        }
    }
    return ""
}

# --- Scala 3 ---------------------------------------------------------------

qc::language scala {
    name     "Scala 3"
    ext      {.sc .scala}
    comment  //
    commentRe {\s*//.*$}
    indent   2
    indentAfter {(?:[\{\[\(]|=>?|:|<-|->|\m(?:then|else|do|yield|try|catch|finally|match|with))\s*$}
    tokens {
        directive {//>[^\n]*}
        comment   {//(?!>)[^\n]*|/\*(?:[^*]|\*(?!/))*(?:\*/)?}
        string    {(?:[[:alpha:]_][[:alnum:]_]*)?(?:"""(?:[^"]|"(?!""))*(?:"""+)?|"(?:[^"\\\n]|\\.)*"?)}
        string    {'(?:\\u[0-9a-fA-F]{4}|\\.|[^'\\\n])'}
        number    {\m(?:0[xX][0-9a-fA-F_]+[lL]?|[0-9][0-9_]*(?:\.[0-9][0-9_]*)?(?:[eE][-+]?[0-9]+)?[lLfFdD]?)\M}
        annot     {@[[:alpha:]_][[:alnum:]_]*}
        word      {[[:alpha:]_][[:alnum:]_]*}
        brace     {[][{}()]}
    }
    words {
        keyword {
            abstract case catch class def do else enum export extends false final
            finally for given if implicit import lazy match new null object
            override package private protected return sealed super then this throw
            trait true try type val var while with yield
            as derives end extension infix inline opaque open transparent using
        }
    }
    defWords {def val var class object trait enum type given}
    capType  type
    sub      { string {{^[[:alpha:]_]} interp {\$\{[^\}\n]*\}?|\$[[:alpha:]_][[:alnum:]_]*}} }
    runners {
        {name scala label Scala exe {scala} args {run %O %F %--A}
         versionRe {Scala version[^:]*:\s*(\S+)}
         optsHint "-S 3.3.4   --dep com.lihaoyi::os-lib:0.11.8   -J -Xmx2g   -q"}
        {name scala-cli label "Scala CLI" exe {scala-cli} args {run %O %F %--A}
         versionRe {Scala version[^:]*:\s*(\S+)}
         optsHint "-S 3.3.4   --dep com.lihaoyi::os-lib:0.11.8   -J -Xmx2g   -q"}
    }
    errPatterns {{%F:([0-9]+)(?::([0-9]+))?}}
    infoRe   {^\[info\]}
    warnRe   {^\[warn\]}
    grayInfo 1
    linters {
        {name scala-compile label "scala compile" useRunner 1
         args {compile %O -O -Wunused:imports,privates,locals -O -deprecation -O -feature %F}
         warnRe {Warning|^\[warn\]} errRe {Error|^\[error\]}
         infoRe {^(?:\[info\]|Compiling|Compiled|Compilation failed|Download|[0-9]+ (?:errors?|warnings?) found)}}
    }
    formatters {
        {name scalafmt label scalafmt useRunner 1 args {fmt %C %F} output inplace
         config {.scalafmt.conf} configArg {--scalafmt-conf %P}}
    }
}

# "scala" (fonte com @main/main/App) ou "sc" (script com instruções soltas).
proc qc::lang::scala::kind {code} {
    if {[regexp {(?n)^\s*@main\M|\mdef\s+main\s*[\[(]|\mextends\s+App\M} $code]} {
        return scala
    }
    return sc
}

proc qc::lang::scala::defaultExt {code} {
    return .[kind $code]
}

proc qc::lang::scala::prepare {code selOnly file name} {
    set ext [string tolower [file extension $file]]
    if {!$selOnly && $ext in {.sc .scala}} {
        set k [string range $ext 1 end]
    } else {
        set k [kind $code]
    }
    if {$k eq "sc"} {
        # o nome do script vira nome de objeto: precisa ser um identificador
        set base [expr {$file eq "" ? "script" : [file rootname [file tail $file]]}]
        set base [regsub -all {[^A-Za-z0-9_]} $base _]
        if {![regexp {^[A-Za-z_]} $base]} {set base "s$base"}
        return [list name $base.sc mode script]
    }
    return [list name [expr {$ext eq ".scala" ? [file tail $file] : "Main.scala"}] mode "fonte .scala"]
}

qc::template scala JVM {// Modelo JVM -- configuração por diretivas "//> using" do scala-cli.
// Diretivas desativadas estão comentadas com "// //>"; remova o "// " para usar.
// Referência: https://scala-cli.virtuslab.org/docs/reference/directives

// versão do Scala e do Java (a JVM é baixada automaticamente se necessário)
//> using scala @VERSION@
//> using jvm 25
// //> using jvm temurin:21

// opções da JVM e propriedades do sistema (System.getProperty)
//> using javaOpt -Xmx1g -Dfile.encoding=UTF-8 --sun-misc-unsafe-memory-access=allow
//> using javaProp app.env=dev

// opções do compilador, incluindo recursos experimentais
//> using options -deprecation -feature -unchecked -Wunused:all
//> using options -experimental
// //> using options -language:experimental.captureChecking
// //> using options -Yexplicit-nulls

// dependências ("::" = biblioteca Scala, ":" = biblioteca Java)
//> using dep com.lihaoyi::os-lib:0.11.8
//> using dep com.lihaoyi::upickle:4.4.3
//> using dep com.lihaoyi::pprint:0.9.6
// //> using dep org.postgresql:postgresql:42.7.4
// //> using toolkit default
//> using test.dep org.scalameta::munit:1.3.6

// outras configurações
// //> using repository sonatype:snapshots
// //> using resourceDir ./resources
// //> using mainClass principal

import upickle.default.*

case class Pessoa(nome: String, idade: Int) derives ReadWriter

@main def principal(args: String*): Unit =
  println(s"Java ${System.getProperty("java.version")} · app.env=${sys.props("app.env")}")
  println(s"Argumentos: ${args.mkString(", ")}")

  val pessoas = Seq(Pessoa("Ana", 31), Pessoa("Bruno", 27))
  val json = write(pessoas, indent = 2)
  println(json)
  pprint.pprintln(read[Seq[Pessoa]](json))

  println(s"Diretório atual: ${os.pwd}")
  os.list(os.pwd).take(5).foreach(p => println(s"  ${p.last}"))
}

qc::template scala Scala.js {// Modelo Scala.js -- configuração por diretivas "//> using" do scala-cli.
// Executa no Node.js (precisa do "node" no PATH).
// Diretivas desativadas estão comentadas com "// //>"; remova o "// " para usar.
// Referência: https://scala-cli.virtuslab.org/docs/guides/advanced/scala-js

//> using scala @VERSION@
//> using platform scala-js
//> using jsVersion 1.22.0

// módulos: es (ECMAScript) | commonjs | nomodule
//> using jsModuleKind es
// modo do linker: dev (rápido) | release (otimizado)
//> using jsMode dev
// //> using jsEmitSourceMaps true
// //> using jsDom true

// opções do compilador, incluindo recursos experimentais
//> using options -deprecation -feature -experimental

// dependências multiplataforma usam "::" também antes da versão
//> using dep com.lihaoyi::upickle::4.4.3
//> using dep com.lihaoyi::pprint::0.9.6
// //> using dep org.scala-js::scalajs-dom::2.8.1
//> using test.dep org.scalameta::munit::1.3.6

import scala.scalajs.js
import scala.scalajs.js.annotation.*
import upickle.default.*

case class Pessoa(nome: String, idade: Int) derives ReadWriter

// função JavaScript nativa exposta ao Scala
@js.native
@JSGlobal("Math")
object JSMath extends js.Object:
  def random(): Double = js.native

@main def principal(): Unit =
  val proc = js.Dynamic.global.process
  println(s"Node ${proc.version} · plataforma ${proc.platform}")

  val json = write(Seq(Pessoa("Ana", 31), Pessoa("Bruno", 27)))
  println(json)
  pprint.pprintln(read[Seq[Pessoa]](json))

  val obj = js.Dictionary[js.Any]("sorteio" -> JSMath.random(), "ok" -> true)
  println(js.JSON.stringify(obj))
}

qc::template scala "Scala Native" {// Modelo Scala Native -- configuração por diretivas "//> using" do scala-cli.
// Gera um executável nativo (precisa do clang/LLVM). A 1ª compilação é lenta.
// Diretivas desativadas estão comentadas com "// //>"; remova o "// " para usar.
// Referência: https://scala-cli.virtuslab.org/docs/guides/advanced/scala-native

//> using scala @VERSION@
//> using platform scala-native
//> using nativeVersion 0.5.12

// modo: debug | release-fast | release-size | release-full
//> using nativeMode debug
// coletor de lixo: immix | commix | boehm | none
//> using nativeGc immix
// otimização no link: none | thin | full
// //> using nativeLto thin

// opções do compilador, incluindo recursos experimentais
//> using options -deprecation -feature -experimental

// dependências multiplataforma usam "::" também antes da versão
//> using dep com.lihaoyi::upickle::4.4.3
//> using dep com.lihaoyi::os-lib::0.11.8
//> using test.dep org.scalameta::munit::1.3.6

import scala.scalanative.unsafe.*
import scala.scalanative.libc.{stdio, stdlib}
import upickle.default.*

case class Pessoa(nome: String, idade: Int) derives ReadWriter

@main def principal(): Unit =
  println(write(Seq(Pessoa("Ana", 31), Pessoa("Bruno", 27))))
  println(s"Diretório atual: ${os.pwd}")

  // chamando a libc diretamente
  Zone:
    stdio.printf(c"Olá do C: %s (HOME=%s)\n", toCString("Scala Native"), stdlib.getenv(c"HOME"))
  stdio.fflush(null)
}

# --- Groovy ------------------------------------------------------------------
# defWordsRe: "def nome", mas não o tipo de "def String s" / "val List<T> xs".
# Scripts rodam com "groovy" (Groovy 2.4 a 6). O log do Java (JUL) sai sem o
# cabeçalho de data/classe que o Groovy 6 põe antes de "Caught:".

# tclint-disable line-length
qc::language groovy {
    name     Groovy
    closeFormat c
    ext      {.groovy .gvy .gy .gsh .gradle}
    comment  //
    commentRe {\s*//.*$}
    indent   4
    indentAfter {(?:[\{\[\(]|->)\s*$}
    tokens {
        directive {^#![^\n]*}
        comment   {//[^\n]*|/\*(?:[^*]|\*(?!/))*(?:\*/)?}
        string    {"""(?:[^"\\]|\\.|"(?!""))*(?:""")?|'''(?:[^'\\]|\\.|'(?!''))*(?:''')?|"(?:[^"\\\n]|\\.)*"?|'(?:[^'\\\n]|\\.)*'?}
        string    {\$/(?:[^/$]|\$[/$]|\$(?![/$])|/(?!\$))*(?:/\$)?}
        string    {[=~][ \t]*(/(?:[^/*\\\n]|\\.)(?:[^/\\\n]|\\.)*/)}
        number    {\m(?:0[xX][0-9a-fA-F_]+|0[bB][01_]+|[0-9][0-9_]*(?:\.[0-9][0-9_]*)?(?:[eE][-+]?[0-9]+)?)[lLiIgGdDfF]?\M}
        annot     {@[[:alpha:]_][[:alnum:]_.]*}
        word      {[[:alpha:]_][[:alnum:]_]*}
        brace     {[][{}()]}
    }
    words {
        keyword {
            abstract as assert async await break case catch class const continue
            def default defer do else enum extends false final finally for goto if
            implements import in instanceof interface module native new non null
            package permits private protected public record return sealed static
            strictfp super switch synchronized this threadsafe throw throws trait
            transient true try val var volatile while yield
        }
        type {boolean byte char double float int long short void}
        builtin {
            println print printf sprintf it delegate owner evaluate sleep use with
            tap each eachWithIndex collect findAll find inject every any grep
        }
    }
    defWords {def val var class interface trait enum record}
    defWordsRe {(?:^|[^\w-])(?:%W)(?:[ \t]+(?:%W))*[ \t]+(%N)(?![ \t]*(?:<[^\n()=]*>)?(?:\[\])*[ \t]+[[:alpha:]_][[:alnum:]_]*[ \t]*(?:[=;,)(]|$))}
    defPatterns {
        {\m(?:val|var|def|final)[ \t]+(?:[A-Z][[:alnum:]_.]*(?:<[^\n()=]*>)?|boolean|byte|char|double|float|int|long|short)(?:\[\])*[ \t]+([[:alpha:]_][[:alnum:]_]*)}
        {^[ \t]*(?:(?:public|private|protected|static|final|abstract|synchronized|default|def)[ \t]+)*(?:[A-Z][[:alnum:]_.]*(?:<[^\n()=]*>)?|void|boolean|byte|char|double|float|int|long|short)(?:\[\])*[ \t]+([[:alpha:]_][[:alnum:]_]*)[ \t]*\(}
    }
    capType  type
    sub      { string {{^(?:"|\$/|/)} interp {\$\{[^\}\n]*\}?|\$[[:alpha:]_][[:alnum:]_]*(?:\.[[:alpha:]_][[:alnum:]_]*)*}} }
    runners {
        {name groovy label Groovy exe {groovy}
         args {-Djava.util.logging.SimpleFormatter.format=%5$s%6$s%n %O %F %A}
         version {--version} versionRe {Groovy Version: (\S+)}
         searchHint "groovy (PATH, GROOVY_HOME ou SDKMAN)"
         optsHint "-cp lib/*   --compile-static   -Dchave=valor   -Dgroovy.grape.report.downloads=true"}
    }
    errPatterns {{%F: ([0-9]+): .*@ line [0-9]+, column ([0-9]+)} {%F: ([0-9]+):} {\(%F:([0-9]+)\)}}
    warnRe   {^WARNING:|^\s*module not found:}
    infoRe   {^\s+at (?:groovy\.|org\.(?:codehaus|apache)\.groovy\.|java\.|jdk\.|sun\.)|^\s+\.\.\. [0-9]+ more|^\s*(?::{2,}|====|file:|https?://|-- artifact|/\S+\.(?:xml|pom|jar)$|tried$)|^(?:Preparing to download|Downloaded )|^\s+\[(?:SUCCESSFUL|NOT REQUIRED|FAILED)}
    linters {
        {name groovyc label groovyc exe {groovyc} nearRunner 1
         args {-d %D/classes %O %F}
         optsKeep {-cp 1 -classpath 1 --classpath 1 --compile-static 0 --type-checked 0 -indy 0}
         groupRe {: [0-9]+: } errRe {.}
         ignoreRe {startup failed:$|^[0-9]+ errors?$}}
        {name npm-groovy-lint label npm-groovy-lint exe {npm-groovy-lint}
         args {--output txt --loglevel warning --failon error %C %F}
         config {.groovylintrc.json .groovylintrc.js .groovylintrc} configArg {--config %P}
         errPatterns {{^\s*([0-9]+)\s+(?:error|warning|info)\M}}
         warnRe {^\s*[0-9]+\s+warning\M} errRe {^\s*[0-9]+\s+error\M}
         ignoreRe {^[│├┌└]|npm-groovy-lint results|^Failure:|^ *[0-9]+ (?:warning|info)\(s\)|\.groovy$|\.gradle$}}
    }
    formatters {
        {name npm-groovy-lint label "npm-groovy-lint --format" exe {npm-groovy-lint}
         args {--format %C %F} output inplace fixIndent 1
         doneRe {npm-groovy-lint results} failRe {NglParseError}
         configDefault groovylintrc.json
         config {.groovylintrc.json .groovylintrc.js .groovylintrc} configArg {--config %P}
         errPatterns {{^\s*([0-9]+)\s+(?:error|warning|info)\M}}
         errRe {^\s*[0-9]+\s+error\M}
         ignoreRe {^[│├┌└]|npm-groovy-lint results|^Failure:|^ *[0-9]+ (?:warning|info)\(s\)|\.groovy$|\.gradle$}}
    }
}
# tclint-enable line-length

# Desestruturação ("def (a, b) = ...", com tipo, "x: a" ou "*resto"): um
# padrão de F12 por posição na lista (o regexp -all não acha sobrepostos).
apply {{} {
    set type {(?:[A-Z][[:alnum:]_.]*(?:<[^\n()=]*>)?|boolean|byte|char|double|float|int|long|short)(?:\[\])*}
    set pre {(?:\*|[[:alpha:]_][[:alnum:]_]*[ \t]*:[ \t]*|TYPE[ \t]+)?}
    set pre [string map [list TYPE $type] $pre]
    for {set k 0} {$k < 8} {incr k} {
        dict lappend ::qc::L(groovy) defPatterns [string cat \
            {\m(?:def|var|val|final)[ \t]*\((?:[^,()\n]*,)} "{$k}" {[ \t]*} $pre \
            {([[:alpha:]_][[:alnum:]_]*)[ \t]*(?=(?:,[^()\n]*)?\)[ \t]*=(?![=~]))}]
    }
}}

# Exceção não tratada no Groovy 6: o log do Java traz "Caught: {0}" e a
# pilha completa (até uma linha em branco); depois vem a pilha já limpa, sem
# os quadros internos do Groovy. Só a segunda é mostrada.
namespace eval qc::lang::groovy {
    variable skip 0
}

proc qc::lang::groovy::stderrLine {line} {
    variable skip
    # @Grab que não resolveu: a mensagem não diz a linha; aponta para o
    # @Grab da dependência no editor
    if {[regexp {unresolved dependency: ([^#\s]+)#([^;\s]+);([^:\]\s]+)} $line -> g a v]} {
        if {[string match "java.lang.RuntimeException:*" $line]} {return {}}
        set n [grabLine $g $a]
        set msg "Dependência não encontrada: $g:$a:$v"
        if {$n > 0} {append msg "  ($::qc::R(name):$n)"}
        return [list stderr $msg]
    }
    if {[string trim $line] eq "Caught: {0}"} {
        set skip 1
        return {}
    }
    if {$skip} {
        if {[string trim $line] eq ""} {
            set skip 0
            return {}
        }
        # 1ª linha: a exceção; depois, quadros "at", "... n more", "Caused by"
        if {$skip == 1 || [regexp {^\s|^Caused by:} $line]} {
            set skip 2
            return {}
        }
        set skip 0
    }
    return -
}

# Linha (do script executado) do @Grab de grupo:artefato, ou 0.
proc qc::lang::groovy::grabLine {g a} {
    upvar #0 ::qc::R R
    if {![info exists R(ed)] || ![winfo exists $R(ed)]} {return 0}
    set q {['"]}
    set ga [::qc::reQuote $g:$a]
    set ma "group\\s*\[:=\]\\s*$q[::qc::reQuote $g]$q.*module\\s*\[:=\]\\s*$q[::qc::reQuote $a]$q"
    set L 0
    foreach ln [split [$R(ed) get 1.0 end-1c] \n] {
        incr L
        if {[string match *@Grab* $ln] && ([regexp -- $ga $ln] || [regexp -- $ma $ln])} {
            set n [expr {$L - $R(lineoff)}]
            return [expr {$n > 0 && $n <= $R(nlines) ? $n : 0}]
        }
    }
    return 0
}

# Palavras-chave contextuais do Groovy (as do Groovy 6 inclusive): também
# valem como nomes ("def val = 5", "record.a", "[async, await]"), então só são
# destacadas em posição de palavra-chave.
namespace eval qc::lang::groovy {
    variable soft {val var record async await defer module trait yield permits sealed non}
    variable mods {(?:(?:public|private|protected|static|final|abstract|synchronized|default)[ \t]+)*}
    variable type {(?:[A-Z][[:alnum:]_.]*(?:<[^\n()=]*>)?|void|boolean|byte|char|double|float|int|long|short)(?:\[\])*}
}

# Também: nome de método declarado com tipo ("String nome(", "static void
# main(") e de variável declarada com tipo ("val String s", "final int n")
# recebem a tag de definição; o tipo nesse caso fica como tipo.
proc qc::lang::groovy::wordTag {word tag txt a} {
    variable soft
    variable mods
    variable type
    set e [expr {$a + [string length $word]}]
    set ls [expr {[string last \n $txt $a] + 1}]
    set before [string range $txt $ls [expr {$a - 1}]]
    set nl [string first \n $txt $e]
    set after [string trimleft [string range $txt $e [expr {$nl < 0 ? "end" : $nl - 1}]] " \t"]
    if {$tag eq "keyword" && $word in $soft} {
        if {$word eq "non"} {
            return [expr {[string match -sealed* [string range $txt $e end]] ? "keyword" : ""}]
        }
        # nome: depois de "." ou "def", antes de atribuição, separador ou fim
        if {[regexp {(?:\.|\mdef[ \t]+)$} $before]} {return ""}
        if {$after eq "" || [regexp {^(?:=(?![=~])|[,;:.)\]\}]|\?\.)} $after]} {return ""}
        if {[string index $after 0] eq "("} {
            # "val (a, b) = ...": desestruturação; fora isso, chamada val(x)
            if {$word in {val var} && [regexp {^\([^()\n]*\)[ \t]*=(?![=~])} $after]} {
                return keyword
            }
            if {$word ne "await"} {return ""}
        }
        return keyword
    }
    if {$tag ne ""} {return $tag}
    # desestruturação: "def (a, b) = ...", "val (int a, String b) = ...",
    # "def (x: a, y: b) = ...", "def (a, *resto) = ..." (o nome é o último
    # termo de cada item)
    if {[regexp {\m(?:def|var|val|final)[ \t]*\([^()\n]*$} $before]
        && [regexp {^(?:,[^()\n]*)?\)[ \t]*=(?![=~])} $after]} {
        return defname
    }
    # "val String s": o tipo continua tipo (não é o nome definido)
    if {[string is upper [string index $word 0]]
        && [regexp {\m(?:val|var|def|final)[ \t]+$} $before]
        && [regexp {^(?:<[^\n()=]*>)?(?:\[\])*[ \t]*[[:alpha:]_]} $after]} {
        return type
    }
    if {[regexp "\\m(?:val|var|def|final)\[ \t\]+$type\[ \t\]+\$" $before]} {return defname}
    if {[string index $after 0] ne "("} {return ""}
    if {[regexp "^\[ \t\]*$mods$type\[ \t\]+\$" $before]} {return defname}
    return ""
}

# Fora do PATH (ex.: aberto pelo menu do sistema): GROOVY_HOME ou SDKMAN.
proc qc::lang::groovy::findExe {rn} {
    set p [auto_execok groovy]
    if {$p ne ""} {return $p}
    set cands {}
    if {[info exists ::env(GROOVY_HOME)]} {lappend cands [file join $::env(GROOVY_HOME) bin groovy]}
    set sdk [expr {[info exists ::env(SDKMAN_DIR)] ? $::env(SDKMAN_DIR) : [file join [::qc::homeDir] .sdkman]}]
    lappend cands [file join $sdk candidates groovy current bin groovy]
    foreach c $cands {
        if {[file executable $c]} {
            # o script groovy precisa do java: o do SDKMAN, se não houver outro
            set java [file join $sdk candidates java current]
            if {![info exists ::env(JAVA_HOME)] && [auto_execok java] eq "" && [file isdirectory $java]} {
                set ::env(JAVA_HOME) $java
            }
            return [list $c]
        }
    }
    return ""
}

qc::template groovy Script {// Script Groovy -- Ctrl+R executa; argumentos em Executar > Opções (Ctrl+E).
// Dependências: @Grab('org.apache.commons:commons-lang3:3.17.0')

String saudacao(String nome) { "Olá, ${nome}!" }

println saudacao('mundo')

def quadrados = (1..5).collect { it * it }
println "Quadrados: $quadrados (soma ${quadrados.sum()})"

def pessoas = [[nome: 'Ana', idade: 31], [nome: 'Bruno', idade: 25]]
pessoas.sort { it.idade }.each { p ->
    println "${p.nome.padRight(6)} ${p.idade}"
}

args.eachWithIndex { a, i -> println "args[$i] = $a" }
}

qc::template groovy "Script com @Grab" {// Dependências do Maven Central com @Grab (Grape). Na 1ª execução elas são
// baixadas para ~/.groovy/grapes, o que demora um pouco; depois vêm do cache.
// Para ver o download: Executar > Opções (Ctrl+E) > -Dgroovy.grape.report.downloads=true
//
// Outras anotações úteis:
//   @GrabResolver(name = 'meu-repo', root = 'https://repo.exemplo.com/maven2/')
//   @GrabExclude('commons-io:commons-io')        // tira uma dependência transitiva
//   @GrabConfig(systemClassLoader = true)        // drivers JDBC (DriverManager)
@Grapes([
    @Grab('org.apache.commons:commons-csv:1.14.0'),
    @Grab(group = 'org.apache.commons', module = 'commons-lang3', version = '3.17.0'),
])
import org.apache.commons.csv.CSVFormat
import org.apache.commons.lang3.StringUtils

def csv = '''
nome,cidade,idade
ana souza,recife,31
bruno lima,porto alegre,25
carla dias,belém,42
'''.trim()

def formato = CSVFormat.DEFAULT.builder()
    .setHeader()
    .setSkipHeaderRecord(true)
    .get()

def registros = formato.parse(new StringReader(csv)).toList()
registros.sort { it.get('idade') as int }.each { r ->
    def nome = StringUtils.capitalize(r.get('nome'))
    def cidade = StringUtils.abbreviate(r.get('cidade'), 10)
    println "${nome.padRight(12)} ${cidade.padRight(10)} ${r.get('idade')}"
}
println "Média de idade: ${registros*.get('idade')*.toInteger().average()}"
}

qc::template groovy "Classe com main" {// Groovy @VERSION@
import groovy.transform.CompileStatic

@CompileStatic
class Main {
    static void main(String[] args) {
        List<Integer> xs = [3, 1, 2]
        println "Ordenado: ${xs.sort()}"
    }
}
}

# --- Scheme (Guile, Chez) --------------------------------------------------

qc::language scheme {
    name     Scheme
    ext      {.scm .ss .sls .sps .sld}
    comment  ;;
    indent   2
    dedentChars ""
    autoPairs {() [] \{\} \"\"}
    rainbow  1
    tokens {
        comment  {;[^\n]*|#\|(?:[^|]|\|(?!#))*(?:\|#)?|#;}
        string   {"(?:[^"\\]|\\.)*"?}
        string   {#\\(?:x[0-9a-fA-F]+|[[:alpha:]]+|[^[:space:]])}
        constant {#(?:true|false|t|f)\M}
        number   {#[xXbBoOdDeEiI][-+0-9a-fA-F./]+}
        symbol   {'[^][\s(){}"';`,|#][^][\s(){}"';`,|]*}
        word     {[^][\s(){}"';`,|#][^][\s(){}"';`,|]*}
        brace    {[][(){}]}
    }
    numberWord {^[-+]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][-+]?[0-9]+)?$|^[-+]?[0-9]+/[0-9]+$}
    words {
        keyword {
            define define* define-syntax define-record-type define-values
            define-library lambda lambda* case-lambda named-lambda
            let let* letrec letrec* let-values let*-values let-syntax
            letrec-syntax if cond case else when unless begin do set! quote
            quasiquote unquote unquote-splicing and or syntax-rules syntax-case
            with-syntax identifier-syntax import library export guard
            parameterize delay delay-force force call/cc
            call-with-current-continuation dynamic-wind receive assert
            module fluid-let include cond-expand =>
        }
        builtin {
            car cdr cons list cadr cddr caar cdar caddr cdddr append reverse length
            list-ref list-tail list-copy memq memv member assq assv assoc map
            for-each filter reduce fold fold-left fold-right apply iota vector
            make-vector vector-ref vector-set! vector-length vector->list
            list->vector vector-map vector-for-each string make-string
            string-length string-ref string-append substring string-copy
            string->symbol symbol->string string->number number->string
            string->list list->string string-upcase string-downcase string=?
            string<? char=? char<? eq? eqv? equal? not null? pair? list? zero?
            positive? negative? odd? even? number? integer? rational? real?
            symbol? string? char? vector? procedure? boolean? + - * / = < > <=
            >= abs min max quotient remainder modulo gcd lcm expt exp log sqrt
            exact inexact exact->inexact inexact->exact floor ceiling round
            truncate display write newline read read-line error raise
            with-exception-handler values call-with-values format void exit
            make-parameter make-hash-table hash-ref hash-set! hashtable-ref
            hashtable-set! make-eq-hashtable make-equal-hashtable
        }
    }
    defWords {define define* define-syntax define-record-type define-values}
    defThroughBrace 1
    docString 1
    pretty   {define λ lambda λ}
    runners {
        {name guile label Guile exe {guile guile3.0} args {--no-auto-compile %O %W %F %A}
         wrapperExt .scm versionRe {Guile\)? ([0-9][0-9.]*)}
         optsHint "-L ./lib   --r7rs   --r6rs"
         errPatterns {{%F:([0-9]+):([0-9]+)}} col0 1
         infoRe {^;;;} warnRe {warning:}
         wrapper {
(setvbuf (current-output-port) 'line)
(use-modules (system base compile))
(let* ((args (cdr (command-line)))
       (file (car args)))
  (set-program-arguments args)
  (load-compiled
   (compile-file file #:output-file (string-append file ".go")
                 #:opts %auto-compilation-options)))
         }}
        {name chez label "Chez Scheme" exe {scheme chez chezscheme petite}
         args {%O --script %F %A} versionRe {([0-9]+\.[0-9][0-9.]*)}
         optsHint "--libdirs ./lib   --optimize-level 2"
         errPatterns {{line ([0-9]+), char ([0-9]+) of %F}} col0 0}
        {name kawa label Kawa exe {kawa} args {%O %F %A}
         versionRe {Kawa ([0-9][0-9.]*)}
         searchHint "kawa (PATH)"
         optsHint "--r7rs   --full-tailcalls   -Dkawa.import.path=./lib/*.scm"
         errPatterns {{%F:([0-9]+):([0-9]+):} {\(%F:([0-9]+)\)}} col0 0
         warnRe {^\S+:[0-9]+:[0-9]+: warning - }
         infoRe {^\s+at (?:gnu\.|kawa\.|java\.|jdk\.|sun\.)|^\s+\.\.\. [0-9]+ more|^Picked up JAVA_TOOL_OPTIONS:|^;; }}
    }
    linters {
        {name guild label "guild compile" runner guile exe {guild guild3.0}
         args {compile -Wunused-variable -Wunbound-variable -Warity-mismatch
               -Wmacro-use-before-definition -Wduplicate-case-datum
               -Wbad-case-datum -Wformat %O -o %D/lint.go %F}
         optsKeep {-L 1 -x 1 --r6rs 0 --r7rs 0}
         errPatterns {{%F:([0-9]+):([0-9]+)}} col0 1 warnRe {warning:} errRe {.}
         ignoreRe {^wrote `|^ice-9/boot-9\.scm:}}
        {name chez-lint label "Chez Scheme (compile)" runner chez useRunner 1
         args {-q %O --script %S %F} scriptExt .ss
         errPatterns {{line ([0-9]+), char ([0-9]+) of %F}} col0 0
         warnRe {^Warning} errRe {^Exception|^Error}
         script {
(let* ([file (cadr (command-line))]
       [sfd (call-with-port (open-file-input-port file)
              (lambda (p) (make-source-file-descriptor file p #t)))]
       [ip (transcoded-port (open-file-input-port file) (native-transcoder))])
  (define (strip x) (if (annotation? x) (annotation-stripped x) x))
  (define (head x) (let ([s (strip x)]) (and (pair? s) (car s))))
  (define (report c)
    (display-condition c (current-error-port))
    (newline (current-error-port)))
  (define (unbound? c)
    (and (message-condition? c)
         (let ([m (condition-message c)])
           (and (>= (string-length m) 23)
                (string=? (substring m 0 23) "attempt to reference un")))))
  ;; compila sem executar; avisos: show? -> mostra e continua; erros: err
  (define (check forms show? err)
    (call/cc
      (lambda (k)
        (with-exception-handler
          (lambda (c)
            (cond
              [(warning? c) (when show? (report c))]
              [else (err c) (k #f)]))
          (lambda ()
            (let-values ([(op get) (open-bytevector-output-port)])
              (compile-to-port forms op)))))))
  (define forms
    (guard (c [#t (report c) (exit 1)])
      (let loop ([acc '()] [bfp 0])
        (let-values ([(x nbfp) (get-datum/annotations ip sfd bfp)])
          (if (eof-object? x) (reverse acc) (loop (cons x acc) nbfp))))))
  ;; 1) como no --script: sintaxe, macros e número de argumentos
  (check forms #t (lambda (c) (report c) (exit 1)))
  ;; 2) como programa, só para achar identificadores não definidos
  (unless (or (null? forms) (memq (head (car forms)) '(library top-level-program)))
    (check (list (if (eq? (head (car forms)) 'import)
                     `(top-level-program ,@forms)
                     `(top-level-program (import (chezscheme)) ,@forms)))
           #f
           (lambda (c) (when (unbound? c) (report c) (exit 1))))))
         }}
        {name kawa-lint label "Kawa (compile)" runner kawa useRunner 1
         args {--warn-undefined-variable --warn-unreachable --warn-void-used
               --warn-uninitialized %O -d %D/classes -C %F}
         optsKeep {--r7rs 0 --scheme 0 --full-tailcalls 0 --no-full-tailcalls 0}
         errPatterns {{%F:([0-9]+):([0-9]+):}} col0 0
         warnRe {: warning - } errRe {.} ignoreRe {^\(compiling }}
    }
}

# Bibliotecas do Guile: guile-procedures.txt (procedimentos em C) e os
# módulos .scm, achados a partir do executável (<prefixo>/share/guile/<versão>).
proc qc::lang::scheme::apiSources {} {
    set rn ""
    foreach r [::qc::lget runners guile] {
        if {[dict get $r name] eq "guile"} {set rn $r}
    }
    if {$rn eq ""} {return {}}
    set exe [lindex [::qc::findExe $rn guile] 0]
    if {$exe eq ""} {return {}}
    for {set i 0} {$i < 10 && [file type $exe] eq "link"} {incr i} {
        set exe [file normalize [file join [file dirname $exe] [file readlink $exe]]]
    }
    set share [file join [file dirname [file dirname $exe]] share guile]
    set vers [lsort -dictionary [glob -nocomplain -directory $share -types d {[0-9]*}]]
    if {![llength $vers]} {return {}}
    set d [lindex $vers end]
    set out {}
    set txt [file join $d guile-procedures.txt]
    if {[file isfile $txt]} {lappend out $txt}
    lappend out $d
    set site [file join $share site [file tail $d]]
    if {[file isdirectory $site]} {lappend out $site}
    return $out
}

# Só os define de nível superior (linha começando por "(").
proc qc::lang::scheme::defQual {lines L name} {
    if {[string index [lindex $lines $L] 0] ne "("} {return ""}
    return $name
}

# Leitor mínimo de s-expressões, para o define-record-type e o import.
# Lê os itens a partir de text[i] até o ")" que fecha a lista (ou o fim) e
# deixa i depois dele. Item: {s nome posição} ou {l itens posição}.
# Com all=1 também entram as strings {t "" posição} e as citações
# {q ' posição} (antes do item citado).
proc qc::lang::scheme::sexpItems {text iVar {all 0}} {
    upvar 1 $iVar i
    set n [string length $text]
    set out {}
    while {$i < $n} {
        set c [string index $text $i]
        if {[string is space $c]} {
            incr i
            continue
        }
        switch -- $c {
            ";" {
                set j [string first \n $text $i]
                set i [expr {$j < 0 ? $n : $j + 1}]
            }
            "(" - "\[" {
                set o $i
                incr i
                lappend out [list l [sexpItems $text i $all] $o]
            }
            ")" - "\]" {
                incr i
                return $out
            }
            "\"" {
                regexp -start $i -indices {\A"(?:[^"\\]|\\.)*"?} $text m
                if {$all} {lappend out [list t "" $i]}
                set i [expr {[lindex $m 1] + 1}]
            }
            "'" - "`" {
                if {$all} {lappend out [list q $c $i]}
                incr i
            }
            "," - "@" {incr i}
            default {
                if {![regexp -start $i -indices {\A(?:#\\(?:x[0-9a-fA-F]+|[[:alpha:]]+|.)|[^][\s(){}";]+)} $text m]} {
                    incr i
                    continue
                }
                lassign $m a z
                lappend out [list s [string range $text $a $z] $a]
                set i [expr {$z + 1}]
            }
        }
    }
    return $out
}

# Nomes criados pelo define-record-type, que não aparecem depois de um
# "(define": construtor, predicado, acessores e modificadores. R6RS
#   (define-record-type ponto (fields x (mutable y)))   -> make-ponto ponto?
#   ponto-x ponto-y ponto-y-set!   (ou os nomes dados: (nome make pred),
#   (mutable y pega-y muda-y))
# e SRFI 9/R7RS, com os nomes escritos no próprio formulário:
#   (define-record-type ponto (make-ponto x y) ponto? (x ponto-x) ...)
# Devolve {nome {posição assinatura doc} ...} (posição: onde o nome, ou o
# campo, aparece; assinatura como numa chamada, ex.: "(ponto-x ponto)").
proc qc::lang::scheme::defsExtra {text} {
    set out {}
    set recs [records $text]
    # campos herdados (parent) de records do mesmo texto
    set fieldsOf [dict create]
    set parentOf [dict create]
    foreach r $recs {
        dict set fieldsOf [dict get $r name] [dict get $r fields]
        dict set parentOf [dict get $r name] [dict get $r parent]
    }
    foreach r $recs {
        set N [dict get $r name]
        set v [string trim $N <>]
        set what "record $N"
        set all [dict get $r fields]
        set p [dict get $r parent]
        set seen [list $N]
        while {$p ne "" && [dict exists $fieldsOf $p] && $p ni $seen} {
            lappend seen $p
            set all [concat [dict get $fieldsOf $p] $all]
            set p [dict get $parentOf $p]
        }
        lassign [dict get $r ctor] cn co cargs
        if {$cn ne ""} {
            if {$cargs eq "*"} {
                set cargs $all
                # pai de outro arquivo: campos desconhecidos
                if {$p ne "" && $p ni $seen} {set cargs [linsert $cargs 0 "<campos de $p>"]}
            }
            set doc [list "Construtor do $what."]
            if {[dict get $r protocol]} {
                set doc [list "Construtor do $what (argumentos definidos pelo protocol)."]
                set cargs [list …]
            }
            lappend out $cn [list $co "([join [concat $cn $cargs]])" $doc]
        }
        lassign [dict get $r pred] pn po
        if {$pn ne ""} {
            lappend out $pn [list $po "($pn obj)" [list "#t se obj é um $what."]]
        }
        foreach f [dict get $r accs] {
            lassign $f kind nm o fld
            if {$kind eq "get"} {
                lappend out $nm [list $o "($nm $v)" [list "Campo $fld do $what."]]
            } else {
                lappend out $nm [list $o "($nm $v $fld)" [list "Muda o campo $fld do $what."]]
            }
        }
    }
    set res {}
    foreach {nm x} $out {
        if {[string index $nm 0] ne "#"} {lappend res $nm $x}
    }
    return $res
}

# Os define-record-type do texto: lista de dicts name parent protocol
# fields (em ordem) ctor {nome posição args|*} pred {nome posição}
# accs {{get|set nome posição campo} ...}.
proc qc::lang::scheme::records {text} {
    set out {}
    foreach m [regexp -all -inline -indices {\(define-record-type(?=[\s(\[])} $text] {
        set i [expr {[lindex $m 1] + 1}]
        if {[catch {sexpItems $text i} items]} {continue}
        lassign $items spec
        set rest [lrange $items 1 end]
        set r [dict create parent "" protocol 0 fields {} ctor {} pred {} accs {}]
        if {[lindex $spec 0] eq "l"} {
            # R6RS (nome construtor predicado)
            lassign [lindex $spec 1] nm c p
            if {[lindex $nm 0] ne "s"} {continue}
            lassign $nm - N off
            if {[lindex $c 0] eq "s"} {dict set r ctor [list [lindex $c 1] [lindex $c 2] *]}
            if {[lindex $p 0] eq "s"} {dict set r pred [lrange $p 1 2]}
            set r6 1
        } elseif {[lindex $spec 0] eq "s"} {
            lassign $spec - N off
            set h [lindex $rest 0]
            set r6 [expr {![llength $rest] || ([lindex $h 0] eq "l" && [lindex $h 1 0 1] in {
                fields parent protocol sealed opaque nongenerative parent-rtd})}]
            if {$r6} {
                dict set r ctor [list make-$N $off *]
                dict set r pred [list $N? $off]
            }
        } else {
            continue
        }
        dict set r name $N
        set accs {}
        set fields {}
        if {$r6} {
            foreach cl $rest {
                if {[lindex $cl 0] ne "l"} {continue}
                set head [lindex $cl 1 0 1]
                if {$head eq "parent" && [lindex $cl 1 1 0] eq "s"} {
                    dict set r parent [lindex $cl 1 1 1]
                }
                if {$head eq "protocol"} {dict set r protocol 1}
                if {$head ne "fields"} {continue}
                foreach f [lrange [lindex $cl 1] 1 end] {
                    if {[lindex $f 0] eq "s"} {
                        lappend fields [lindex $f 1]
                        lappend accs [list get $N-[lindex $f 1] [lindex $f 2] [lindex $f 1]]
                        continue
                    }
                    lassign [lindex $f 1] kind fn acc mod
                    if {[lindex $fn 0] ne "s"} {continue}
                    set fo [lindex $fn 2]
                    set fname [lindex $fn 1]
                    lappend fields $fname
                    lappend accs [list get [expr {$acc ne "" ? [lindex $acc 1] : "$N-$fname"}] \
                        [expr {$acc ne "" ? [lindex $acc 2] : $fo}] $fname]
                    if {[lindex $kind 1] eq "mutable"} {
                        lappend accs [list set [expr {$mod ne "" ? [lindex $mod 1] : "$N-$fname-set!"}] \
                            [expr {$mod ne "" ? [lindex $mod 2] : $fo}] $fname]
                    }
                }
            }
        } else {
            # SRFI 9 / R7RS: (construtor campo ...) ou só o nome (todos os
            # campos), predicado e (campo acessor ?modificador?)
            lassign $rest c p
            if {[lindex $c 0] eq "l"} {
                set cs [lindex $c 1]
                if {[lindex $cs 0 0] eq "s"} {
                    set args {}
                    foreach x [lrange $cs 1 end] {
                        if {[lindex $x 0] eq "s"} {lappend args [lindex $x 1]}
                    }
                    dict set r ctor [list [lindex $cs 0 1] [lindex $cs 0 2] $args]
                }
            } elseif {[lindex $c 0] eq "s"} {
                dict set r ctor [list [lindex $c 1] [lindex $c 2] *]
            }
            if {[lindex $p 0] eq "s"} {dict set r pred [lrange $p 1 2]}
            foreach f [lrange $rest 2 end] {
                if {[lindex $f 0] eq "s"} {
                    lappend fields [lindex $f 1]
                    continue
                }
                if {[lindex $f 0] ne "l"} {continue}
                lassign [lindex $f 1] fn acc mod
                if {[lindex $fn 0] ne "s"} {continue}
                lappend fields [lindex $fn 1]
                if {[lindex $acc 0] eq "s"} {
                    lappend accs [list get [lindex $acc 1] [lindex $acc 2] [lindex $fn 1]]
                }
                if {[lindex $mod 0] eq "s"} {
                    lappend accs [list set [lindex $mod 1] [lindex $mod 2] [lindex $fn 1]]
                }
            }
        }
        dict set r fields $fields
        dict set r accs $accs
        lappend out $r
    }
    return $out
}

# hook lint (sem verificador externo) e lintExtra (depois dele): chamadas
# aos procedimentos gerados pelos define-record-type do texto com o número
# errado de argumentos. Nomes também definidos com define são ignorados.
proc qc::lang::scheme::lint {text} {
    if {[string first define-record-type $text] < 0} {return {}}
    set ar [dict create]
    foreach {nm x} [defsExtra $text] {
        set sig [lindex $x 1]
        if {[string match *…* $sig] || [string match *<campos* $sig]} {continue}
        dict set ar $nm [list [expr {[llength [string range $sig 1 end-1]] - 1}] $sig]
    }
    foreach {- nm} [regexp -all -inline -- {\((?:define\*?|define-public|define-syntax)\s+\(?([^][\s()"';]+)} $text] {
        dict unset ar $nm
    }
    if {![dict size $ar]} {return {}}
    set starts {}
    set o 0
    foreach ln [split $text \n] {
        lappend starts $o
        incr o [expr {[string length $ln] + 1}]
    }
    set i 0
    if {[catch {sexpItems $text i 1} items]} {return {}}
    set out {}
    arityWalk $items $ar $starts out
    return $out
}

proc qc::lang::scheme::arityWalk {items ar starts outVar} {
    upvar 1 $outVar out
    set quoted 0
    foreach it $items {
        # dado citado: '(...) e `(...) não são chamadas
        if {[lindex $it 0] eq "q"} {
            set quoted 1
            continue
        }
        if {$quoted} {
            set quoted 0
            continue
        }
        if {[lindex $it 0] ne "l"} {continue}
        set sub [lindex $it 1]
        set head [lindex $sub 0]
        if {[lindex $head 0] eq "s"} {
            set h [lindex $head 1]
            # o próprio formulário (campos, construtor) e dados citados
            if {$h in {define-record-type quote quasiquote}} {continue}
            if {[dict exists $ar $h]} {
                lassign [dict get $ar $h] want sig
                # argumentos: sem as citações e os prefixos de vetor (#(...))
                set got 0
                foreach x [lrange $sub 1 end] {
                    if {[lindex $x 0] eq "q"} {continue}
                    if {[lindex $x 0] eq "s" && [regexp {^#(?:u8|vu8)?$} [lindex $x 1]]} {continue}
                    incr got
                }
                if {$got != $want} {
                    set a [lindex $it 2]
                    set L [lsearch -bisect -integer $starts $a]
                    set c [expr {$a - [lindex $starts $L] + 1}]
                    lappend out [list [expr {$L + 1}] $c \
                        "$h espera $want argumento(s), recebeu $got: $sig" 1]
                }
            }
        }
        arityWalk $sub $ar $starts out
    }
}

proc qc::lang::scheme::lintExtra {text} {
    return [lint $text]
}

# hook sigMore: a assinatura de "(define-syntax nome" é só essa linha (o nome
# não vem depois de um parêntese); no lugar dela, os padrões do syntax-rules
# ou do syntax-case, como numa chamada: (_ a b ...) -> (nome a b ...).
proc qc::lang::scheme::sigMore {lines L col sig E} {
    set line [lindex $lines $L]
    if {![regexp -indices {\((?:define-syntax|let-syntax|letrec-syntax)\s+$} \
            [string range $line 0 $col-1] m]} {
        return [list $sig $E]
    }
    set text [join [lrange $lines $L [expr {$L + 200}]] \n]
    set i [expr {[lindex $m 0] + 1}]
    if {[catch {sexpItems $text i} items] || [llength $items] < 3} {
        return [list $sig $E]
    }
    set name [lindex $items 1 1]
    set pats {}
    macroPatterns [lindex $items 2] 0 pats
    if {![llength $pats]} {return [list $sig $E]}
    set out {}
    foreach p $pats {
        if {[llength $out] >= 8} {
            lappend out "…"
            break
        }
        if {[lindex $p 0] eq "s"} {
            # macro de identificador: o padrão é só o nome
            set s $name
        } else {
            set a [lindex $p 2]
            set k [expr {$a + 1}]
            sexpItems $text k
            set sub [lindex $p 1]
            set from [expr {[llength $sub] && [lindex $sub 0 0] eq "s"
                ? [lindex $sub 0 2] + [string length [lindex $sub 0 1]] : $a + 1}]
            set s "($name[string range $text $from $k-1]"
            regsub -all {\s+} $s " " s
            regsub {\( } $s "(" s
        }
        if {[string length $s] > 150} {set s "[string range $s 0 148]…"}
        if {$s ni $out} {lappend out $s}
    }
    return [list [join $out \n] $E]
}

# Padrões (itens de sexpItems) das cláusulas do primeiro syntax-rules ou
# syntax-case dentro de it (ex.: (lambda (stx) (syntax-case stx () ...))).
proc qc::lang::scheme::macroPatterns {it depth outVar} {
    upvar 1 $outVar out
    if {[lindex $it 0] ne "l" || $depth > 4} {return 0}
    set sub [lindex $it 1]
    set h [lindex $sub 0]
    set skip 0
    if {[lindex $h 0] eq "s"} {
        switch -- [lindex $h 1] {
            syntax-rules {
                # (syntax-rules (literais) cláusula ...), R7RS também
                # (syntax-rules elipse (literais) cláusula ...)
                set skip [expr {[lindex $sub 1 0] eq "s" ? 3 : 2}]
            }
            syntax-case {set skip 3}
        }
    }
    if {$skip} {
        foreach c [lrange $sub $skip end] {
            if {[lindex $c 0] eq "l" && [llength [lindex $c 1]]} {
                lappend out [lindex $c 1 0]
            }
        }
        return 1
    }
    foreach x $sub {
        if {[macroPatterns $x [expr {$depth + 1}] out]} {return 1}
    }
    return 0
}

# hook acMore: nomes gerados pelos define-record-type das abas abertas
# (construtor, predicado, acessores), com a assinatura ao lado, mesmo antes
# de aparecerem no texto.
proc qc::lang::scheme::acMore {prefix} {
    if {$prefix eq ""} {return {}}
    set out {}
    set seen {}
    set eds [list $::qc::ed]
    foreach w $::qc::tabs {
        if {$w ne $::qc::ed && [string match scheme* $::qc::TB($w,lang)]} {lappend eds $w}
    }
    foreach w $eds {
        if {![winfo exists $w]} {continue}
        set text [$w get 1.0 end-1c]
        if {[string first define-record-type $text] < 0} {continue}
        foreach {nm x} [defsExtra $text] {
            if {![string match $prefix* $nm] || [dict exists $seen $nm]} {continue}
            dict set seen $nm 1
            lappend out [list "$nm  [lindex $x 1]" $nm {}]
        }
    }
    return $out
}

# Bibliotecas citadas nos (import ...) do texto: lista de nomes, cada um
# uma lista de símbolos ((web router) -> {web router}). Desembrulha only,
# except, prefix, rename, for e library.
proc qc::lang::scheme::importSpecs {text} {
    set out {}
    foreach m [regexp -all -inline -indices {\(import(?=[\s(\[)])} $text] {
        set i [expr {[lindex $m 1] + 1}]
        if {[catch {sexpItems $text i} items]} {continue}
        foreach it $items {
            while {
                [lindex $it 0] eq "l"
                && [lindex $it 1 0 1] in {only except prefix rename for library}
            } {set it [lindex $it 1 1]}
            if {[lindex $it 0] ne "l"} {continue}
            set names {}
            foreach c [lindex $it 1] {
                if {[lindex $c 0] eq "s"} {lappend names [lindex $c 1]}
            }
            if {[llength $names]} {lappend out $names}
        }
    }
    return $out
}

# Arquivos das bibliotecas do projeto importadas pelo código:
# (import (web router)) -> web/router.sls (ou .sld, .ss, .scm), procurado a
# partir da pasta do arquivo, das acima dela e da pasta aberta. Segue os
# imports das bibliotecas encontradas (até 3 níveis).
proc qc::lang::scheme::importFiles {text file} {
    set bases {}
    if {$file ne ""} {
        set d [file dirname $file]
        for {set k 0} {$k < 5} {incr k} {
            lappend bases $d
            set up [file dirname $d]
            if {$up eq $d} {break}
            set d $up
        }
    }
    set fo $::qc::cfg(folder)
    if {$fo ne "" && $fo ni $bases} {lappend bases $fo}
    set out {}
    set seen {}
    set queue [list $text]
    for {set depth 0} {$depth < 3 && [llength $queue]} {incr depth} {
        set next {}
        foreach t $queue {
            foreach spec [importSpecs $t] {
                if {[dict exists $seen $spec]} {continue}
                dict set seen $spec 1
                set rel [join $spec /]
                set hit ""
                foreach b $bases {
                    foreach e {.sls .sld .ss .scm} {
                        set f [file join $b $rel$e]
                        if {[file isfile $f]} {
                            set hit [file normalize $f]
                            break
                        }
                    }
                    if {$hit ne ""} {break}
                }
                if {$hit eq "" || $hit in $out} {continue}
                lappend out $hit
                if {![catch {::qc::readFile $hit} data]} {lappend next $data}
            }
        }
        set queue $next
    }
    return $out
}

# guile-procedures.txt: blocos separados por form feed, cada um com uma ou
# mais linhas "- Scheme Procedure: nome args" e o texto indentado.
proc qc::lang::scheme::apiParse {f data} {
    if {[file tail $f] ne "guile-procedures.txt"} {return -}
    set out {}
    foreach blk [lrange [split $data \f] 1 end] {
        set lines [split $blk \n]
        set name [string trim [lindex $lines 0]]
        if {$name eq ""} {continue}
        set sigs {}
        set doc {}
        foreach l [lrange $lines 1 end] {
            if {[regexp {^- Scheme Procedure: (.*)$} $l -> s]} {
                lappend sigs "([string trim $s])"
            } elseif {
                [llength $sigs] && [llength $doc] < 14
                && ([string trim $l] ne "" || [llength $doc])
            } {
                lappend doc [string trimright $l]
            }
        }
        if {![llength $sigs]} {continue}
        # tira a indentação comum e as linhas vazias do fim
        while {[llength $doc] && [string trim [lindex $doc end]] eq ""} {
            set doc [lrange $doc 0 end-1]
        }
        set doc [lmap l $doc {regsub {^     } $l {}}]
        lappend out [list $name [list $f "" $name 0 0 [join $sigs \n] {} $doc $name]]
    }
    return $out
}

# Indentação estilo Lisp: um nível além do "(" que envolve o cursor.
proc qc::lang::scheme::newlineIndent {} {
    set p [::qc::enclosingOpen insert]
    if {$p eq ""} {return ""}
    set col [lindex [split $p .] 1]
    return [string repeat " " [expr {$col + [::qc::lget indent]}]]
}

# --- formatação (reindentação no estilo Lisp) --------------------------------
# Regras do scheme-mode do Emacs: formas especiais têm N argumentos
# "distinguidos" (4 colunas além do "(" quando vão para outra linha) e o
# corpo (2 colunas); define* e def*: só corpo. Chamadas com argumento na
# linha da cabeça alinham com ele; senão, e em listas de dados ('(...),
# #(...), ((...) ...)), 1 coluna além do "(".
# Linhas dentro de strings e de #| |# não mudam; ";;;" fica na coluna 0.

namespace eval qc::lang::scheme {
    # forma -> nº de argumentos distinguidos
    variable specForms {
        begin 0 case 1 delay 0 delay-force 0 do 2 lambda 1 lambda* 1 λ 1
        named-lambda 2 let 1 let/named 2 let* 1
        letrec 1 letrec* 1 let-values 1 let*-values 1 let-syntax 1
        letrec-syntax 1 let-optional 2 let-optional* 2 let-keywords 3
        let-keywords* 3 syntax-rules 1 syntax-case 2 with-syntax 1
        call-with-input-file 1 call-with-output-file 1 call-with-port 1
        call-with-values 1 with-input-from-file 1 with-output-to-file 1
        with-input-from-port 1 with-output-to-port 1 with-fluids 1
        with-mutex 1 dynamic-wind 3 when 1 unless 1 library 1 module 1
        parameterize 1 guard 1 receive 2 fluid-let 1 match 1 match-lambda 0
        match-lambda* 0 match-let 1 match-let* 1 eval-when 1 while 1
        unwind-protect 1 try-catch 1 try-finally 1 synchronized 1
        object 1 reset 0 shift 1 async 0 trace-lambda 1 trace-let 1
    }
}

# Nº de argumentos distinguidos da forma h, ou -1 (chamada comum).
proc qc::lang::scheme::specN {h} {
    variable specForms
    if {[dict exists $specForms $h]} {return [dict get $specForms $h]}
    if {[string match def* $h]} {return 0}
    return -1
}

# Pilha: um item por "(" aberto -- coluna, dados?, cabeça, linha da cabeça,
# coluna do 1º argumento na linha da cabeça (-1 = nenhum), nº de elementos.
proc qc::lang::scheme::indentFor {stack ind} {
    if {![llength $stack]} {return 0}
    lassign [lindex $stack end] col data head - argCol count
    if {$data || $head eq ""} {return [expr {$col + 1}]}
    set n [specN $head]
    if {$n >= 0} {
        # o elemento desta linha é o de índice count (0 = cabeça)
        return [expr {$col + ($count >= 1 && $count <= $n ? 2 * $ind : $ind)}]
    }
    if {$argCol >= 0} {return $argCol}
    return [expr {$col + 1}]
}

# Registra um elemento (átomo, string ou lista) na lista aberta.
proc qc::lang::scheme::element {stackVar col sym ln} {
    upvar 1 $stackVar stack
    if {![llength $stack]} {return}
    lassign [lindex $stack end] c data head hl argCol count
    if {$count == 0} {
        set head [expr {[string is double -strict $sym] ? "" : $sym}]
        set hl $ln
    } elseif {$count == 1} {
        if {$hl == $ln} {set argCol $col}
        # let nomeado: (let loop ((...)) ...)
        if {$head eq "let" && $sym ne ""} {set head let/named}
    }
    incr count
    lset stack end [list $c $data $head $hl $argCol $count]
}

proc qc::lang::scheme::reformat {text} {
    set ind [::qc::lget indent scheme]
    set stack {}
    set inStr 0
    set bc 0
    set out {}
    set ln 0
    set delims [list " " \t ( ) \[ \] \" ";"]
    foreach line [split $text \n] {
        incr ln
        if {$inStr || $bc} {
            set new $line
        } else {
            set new [string trimleft $line " \t"]
            if {$new eq ""} {
                lappend out ""
                continue
            }
            if {![string match ";;;*" $new]} {
                set new [string repeat " " [indentFor $stack $ind]]$new
            }
        }
        set chars [split $new ""]
        set n [llength $chars]
        set pend -1
        set pdata 0
        set i 0
        while {$i < $n} {
            set c [lindex $chars $i]
            set d [lindex $chars $i+1]
            if {$inStr} {
                if {$c eq "\\"} {
                    incr i 2
                    continue
                }
                if {$c eq "\""} {set inStr 0}
                incr i
                continue
            }
            if {$bc} {
                if {$c eq "|" && $d eq "#"} {
                    incr bc -1
                    incr i 2
                } elseif {$c eq "#" && $d eq "|"} {
                    incr bc
                    incr i 2
                } else {
                    incr i
                }
                continue
            }
            switch -- $c {
                " " - "\t" {
                    incr i
                    continue
                }
                ";" {break}
                "\"" {
                    element stack [expr {$pend >= 0 ? $pend : $i}] "" $ln
                    set pend -1
                    set pdata 0
                    set inStr 1
                    incr i
                    continue
                }
                "(" - "[" {
                    element stack [expr {$pend >= 0 ? $pend : $i}] "" $ln
                    lappend stack [list $i $pdata "" 0 -1 0]
                    set pend -1
                    set pdata 0
                    incr i
                    continue
                }
                ")" - "]" {
                    if {[llength $stack]} {set stack [lrange $stack 0 end-1]}
                    set pend -1
                    set pdata 0
                    incr i
                    continue
                }
                "'" - "`" - "," {
                    if {$pend < 0} {set pend $i}
                    set pdata [expr {$c eq "'"}]
                    incr i [expr {$c eq "," && $d eq "@" ? 2 : 1}]
                    continue
                }
                "#" {
                    if {$d eq "|"} {
                        incr bc
                        incr i 2
                        continue
                    }
                    if {$d eq ";"} {
                        incr i 2
                        continue
                    }
                    if {$d eq "("} {
                        if {$pend < 0} {set pend $i}
                        set pdata 1
                        incr i
                        continue
                    }
                    if {$d in {' ` ,}} {
                        # #' #` #, #,@ (sintaxe: modelos são código)
                        if {$pend < 0} {set pend $i}
                        set pdata 0
                        incr i [expr {$d eq "," && [lindex $chars $i+2] eq "@" ? 3 : 2}]
                        continue
                    }
                    if {$d eq "\\"} {
                        # caractere: #\( #\; #\space ...
                        element stack [expr {$pend >= 0 ? $pend : $i}] "" $ln
                        set pend -1
                        set pdata 0
                        incr i 3
                        while {$i < $n && [lindex $chars $i] ni $delims} {incr i}
                        continue
                    }
                }
            }
            # átomo
            set j $i
            while {$j < $n && [lindex $chars $j] ni $delims} {
                if {[lindex $chars $j] eq "|"} {
                    incr j
                    while {$j < $n && [lindex $chars $j] ne "|"} {incr j}
                }
                incr j
            }
            set tok [join [lrange $chars $i $j-1] ""]
            if {[string index $tok 0] eq "#" && [lindex $chars $j] eq "("} {
                # #u8( #vu8( ...: prefixo de vetor
                if {$pend < 0} {set pend $i}
                set pdata 1
            } else {
                element stack [expr {$pend >= 0 ? $pend : $i}] $tok $ln
                set pend -1
                set pdata 0
            }
            set i $j
        }
        if {!$inStr} {set new [string trimright $new " \t"]}
        lappend out $new
    }
    return [join $out \n]
}

# --- Implementações de Scheme -------------------------------------------------
# Chez, Guile e Kawa usam as mesmas extensões: cada uma é uma linguagem
# própria no combo (scheme-chez, scheme-guile, scheme-kawa), derivada da
# "scheme" acima (que não aparece na lista), com só o seu runner, o seu
# linter e as suas palavras. Ao abrir um arquivo, a implementação vem do
# hook detect (cabeçalho do Emacs/Geiser, shebang ou o próprio código); sem
# indicação, fica a primeira instalada, nesta ordem.

namespace eval qc::lang::scheme {
    # id -> rótulo runner palavras-extras defWords-extras
    variable dialects {
        scheme-chez {
            name "Scheme (Chez)" runner chez
            words {
                keyword {
                    define-ftype foreign-procedure foreign-callable
                    trace-define trace-lambda trace-let trace untrace time
                    record-case define-property meta
                }
                builtin {
                    load-shared-object printf fprintf pretty-print
                    ftype-ref ftype-set! ftype-pointer-address
                    make-ftype-pointer foreign-alloc foreign-free foreign-ref
                    foreign-set! foreign-sizeof
                }
            }
            defWords {define-ftype trace-define define-property}
        }
        scheme-guile {
            name "Scheme (Guile)" runner guile
            words {
                keyword {
                    define-module use-modules define-public define-syntax-rule
                    eval-when with-fluids define-once
                }
                builtin {}
            }
            defWords {define-public define-syntax-rule define-once}
        }
        scheme-kawa {
            name "Scheme (Kawa)" runner kawa
            words {
                keyword {
                    define-simple-class define-class define-alias
                    define-constant define-private define-variable define-enum
                    define-macro defmacro define-early-constant
                    define-namespace define-private-alias module-name
                    module-export module-static module-compile-options require
                    try-catch try-finally synchronized object this future lazy
                    include-relative include-ci
                    reset shift async
                    define-foreign-procedure define-foreign-struct
                    trace untrace time
                }
                builtin {
                    invoke invoke-static invoke-special field static-field
                    slot-ref instance? as make primitive-throw runnable eager
                    force* make-promise promise-set-value!
                    promise-set-exception! promise-set-alias!
                    promise-set-thunk!
                    call-with-reset call-with-shift make-coroutine-generator
                    generator->list with-effect-handler perform await
                    foreign-library foreign-procedure foreign-callback
                    foreign-alloc foreign-ref foreign-set! foreign-sizeof
                    foreign-struct foreign-struct-ref foreign-struct-set!
                    string->pointer pointer->string foreign-null?
                    disassemble
                }
                constant {foreign-null}
            }
            defWords {
                define-simple-class define-class define-alias define-constant
                define-private define-variable define-enum define-macro
                defmacro define-early-constant define-private-alias
                define-foreign-procedure define-foreign-struct
            }
            tokens {
                constant {#!(?:optional|rest|key|eof|void|null|default|fold-case|no-fold-case)\M}
            }
        }
    }
    # nome usado no cabeçalho/shebang -> id
    variable dialectNames {
        chez scheme-chez chezscheme scheme-chez petite scheme-chez
        scheme scheme-chez scheme-script scheme-chez
        guile scheme-guile kawa scheme-kawa
    }
}

# Implementação indicada no arquivo, ou "":
#   ;; -*- mode: scheme; geiser-scheme: kawa -*-    (1ª ou 2ª linha, Emacs)
#   ;; Local Variables: ... geiser-scheme: guile ... ;; End:   (no fim)
#   #!/usr/bin/env guile  |  #!/usr/bin/scheme --script  |  #!/usr/bin/env kawa
# ou, sem isso, pistas no código: (use-modules ...)/(ice-9 ...) = Guile,
# (chezscheme) = Chez, (kawa ...), define-simple-class, module-name,
# (import (class java.util ...)) e as diretivas ";;> using" = Kawa.
proc qc::lang::scheme::detect {data path} {
    variable dialectNames
    set lines [split [string range $data 0 2000] \n]
    foreach l [lrange $lines 0 1] {
        if {[regexp -nocase -- {-\*-.*\mgeiser-scheme:\s*([-\w]+)} $l -> v]} {
            return [dialectOf $v]
        }
    }
    set tail [string range $data end-3000 end]
    if {[regexp -nocase {Local Variables:.*\mgeiser-scheme:\s*([-\w]+)} $tail -> v]} {
        return [dialectOf $v]
    }
    if {[regexp {^#!\s*(\S+)(?:[ \t]+(?:-S[ \t]+)?(\S+))?} [lindex $lines 0] -> p1 p2]} {
        set prog [file tail $p1]
        if {$prog eq "env"} {set prog [file tail $p2]}
        regsub {[0-9.]+$} $prog {} prog
        set id [dialectOf $prog]
        if {$id ne ""} {return $id}
    }
    set code [string range $data 0 20000]
    if {[regexp {\((?:use-modules|define-module)\M|\(ice-9 } $code]} {return scheme-guile}
    if {[regexp {\(chezscheme\)} $code]} {return scheme-chez}
    if {[regexp {\(kawa [-\w]+\)|\((?:define-simple-class|module-name|define-alias)\M} $code]} {
        return scheme-kawa
    }
    if {[regexp {\(class [[:alpha:]][\w.]*\.[\w]+[\s)]|(?:^|\n);;> using } $code]} {
        return scheme-kawa
    }
    return ""
}

proc qc::lang::scheme::dialectOf {name} {
    variable dialectNames
    set name [string tolower $name]
    if {[dict exists $dialectNames $name]} {return [dict get $dialectNames $name]}
    if {$name in $::qc::langs} {return $name}
    return ""
}

# Linguagem > Indicar implementação no arquivo: grava (ou atualiza) o
# cabeçalho -*- geiser-scheme: ... -*- na 1ª linha (2ª, após um shebang).
proc qc::lang::scheme::writeHeader {} {
    variable dialects
    set id $::qc::lang
    if {![dict exists $dialects $id]} {
        set ::qc::status "A linguagem atual não é uma implementação de Scheme"
        return
    }
    set r [dict get $dialects $id runner]
    set w $::qc::ed
    set ln 1
    if {[$w get 1.0 1.2] eq "#!"} {set ln 2}
    set l [$w get $ln.0 "$ln.0 lineend"]
    if {[regexp -indices -nocase {(\mgeiser-scheme:\s*)([-\w]+)} $l -> - v]} {
        lassign $v a b
        $w replace $ln.$a $ln.[incr b] $r
    } elseif {[regexp -indices -- {-\*-(.*?)-\*-} $l -> body]} {
        lassign $body a b
        set vars [string trimright [string trim [string range $l $a $b]] ";"]
        if {$vars ne ""} {append vars ";"}
        $w replace $ln.$a $ln.[incr b] " [string trimleft "$vars geiser-scheme: $r"] "
    } else {
        $w insert $ln.0 ";; -*- mode: scheme; geiser-scheme: $r -*-\n"
    }
    ::qc::highlight
    set ::qc::status "Cabeçalho gravado: geiser-scheme: $r"
}

# Configurações antigas de "scheme" passam para cada implementação.
proc qc::lang::scheme::migrateCfg {} {
    variable dialects
    upvar #0 ::qc::cfg cfg
    set old [expr {[info exists cfg(runner.scheme)] ? $cfg(runner.scheme) : ""}]
    foreach {id spec} $dialects {
        set r [dict get $spec runner]
        foreach k [list fmtsave exe.$r opts args] {
            if {$k in {opts args} && $old ne $r} {continue}
            if {[info exists cfg($k.scheme)] && ![info exists cfg($k.$id)]} {
                set cfg($k.$id) $cfg($k.scheme)
            }
        }
    }
    if {[info exists cfg(lang)] && $cfg(lang) eq "scheme"} {
        set cfg(lang) [::qc::langAlias scheme]
    }
}

# Registra as implementações (depois de todos os hooks da "scheme").
apply {{} {
    upvar #0 ::qc::lang::scheme::dialects dialects
    set base $::qc::L(scheme)
    foreach {id spec} $dialects {
        set d $base
        set r [dict get $spec runner]
        dict set d name [dict get $spec name]
        dict set d runners [lmap x [dict get $base runners] {
            if {[dict get $x name] ne $r} continue
            set x
        }]
        dict set d linters [lmap x [dict get $base linters] {
            if {[dict exists $x runner] && [dict get $x runner] ne $r} continue
            set x
        }]
        set words [dict get $base words]
        dict for {tag list} [dict get $spec words] {
            dict lappend words $tag {*}$list
        }
        dict set d words $words
        dict lappend d defWords {*}[dict get $spec defWords]
        if {[dict exists $spec tokens]} {
            # antes dos números (tokens é lista: chaves repetidas)
            set tk [dict get $base tokens]
            set i [lsearch -exact -start 0 [lmap {k v} $tk {set k}] number]
            dict set d tokens [linsert $tk [expr {2 * $i}] {*}[dict get $spec tokens]]
        }
        ::qc::language $id $d
        foreach p [info procs ::qc::lang::scheme::*] {
            set n [namespace tail $p]
            if {$n eq "apiSources" && $r ne "guile"} {continue}
            interp alias {} ::qc::lang::${id}::$n {} $p
        }
    }
    # "scheme" fica só como base (e apelido: ver qc::langAlias)
    set ::qc::langs [lsearch -all -inline -not -exact $::qc::langs scheme]
}}

# --- OCaml / OxCaml ----------------------------------------------------------

# tclint-disable line-length
qc::language ocaml {
    name       "OCaml"
    ext        {.ml .mli .mlx}
    comment    "(*"
    commentEnd "*)"
    indent     2
    autoPairs  {() [] \{\} \"\"}
    indentAfter {(?:=|->|\m(?:then|else|do|begin|struct|sig|object|in|with|try|fun|function)|[\{\[\(])\s*$}
    rainbow  1
    tokens {
        comment   {\(\*(?:[^*]|\*(?!\)))*(?:\*\))?}
        directive {^[ \t]*(#[a-z_]+)}
        string    {"(?:[^"\\]|\\.)*"?}
        string    {\{\|(?:[^|]|\|(?!\}))*(?:\|\})?}
        string    {'(?:\\(?:[\\'"ntbr ]|[0-9]{3}|x[0-9a-fA-F]{2}|o[0-7]{3})|[^\\'\n])'}
        type      {'[a-z_][A-Za-z0-9_]*}
        number    {\m(?:0[xX][0-9a-fA-F_]+|0[oO][0-7_]+|0[bB][01_]+|[0-9][0-9_]*(?:\.[0-9_]*)?(?:[eE][-+]?[0-9]+)?)[lLn]?\M}
        annot     {\[@@?@?[A-Za-z_.]+|\[%%?[A-Za-z_.]+}
        word      {[A-Za-z_][A-Za-z0-9_']*}
        brace     {[][(){}]}
    }
    words {
        keyword {
            and as assert begin class constraint do done downto else end exception
            external false for fun function functor if in include inherit
            initializer lazy let match method module mutable new nonrec object of
            open or private rec sig struct then to true try type val virtual when
            while with lsl lsr asr land lor lxor mod
            local_ stack_ exclave_ global_ unique_ once_ many_ portable_ kind_abbrev_
        }
        builtin {
            print_endline print_string print_int print_float print_char
            print_newline prerr_endline string_of_int int_of_string
            string_of_float float_of_string failwith invalid_arg raise ignore fst
            snd not ref incr decr
        }
    }
    defWords {let rec and type module val external method}
    capType  type
    runners {
        {name ocaml label OCaml exe {ocaml} args {%O %F %A} version {-version}
         versionRe {version (\S+)} optsHint "-I +unix unix.cma   -w +a   -rectypes"}
        {name oxcaml label OxCaml exe {} args {%O %F %A} version {-version}
         searchHint "switch opam ~/.opam/*ox*/bin/ocaml ou OPAM_SWITCH_PREFIX"
         versionRe {version (\S+)} optsHint "-extension-universe beta   -w +a"}
    }
    errPatterns {{File "%F", lines? ([0-9]+)(?:-[0-9]+)?, characters ([0-9]+)}
                 {File "%F", lines? ([0-9]+)}}
    col0     1
    warnRe   {^(?:Warning|Alert)\M}
    linters {
        {name ocamlc label "ocamlc -c" exe {ocamlc.opt ocamlc} nearRunner 1
         args {-c -w +a-4-29-40-41-42-44-45-48-58-59-60-66-70 -I %R %O %F}
         optsKeep {-I 1 -w 1 -alert 1 -open 1 -ppx 1 -rectypes 0 -principal 0
                   -strict-sequence 0 -nolabels 0 -extension 1 -extension-universe 1}
         groupRe {^File "} warnRe {^(?:Warning|Alert)\M|^Error \((?:warning|alert)}
         errRe {^Error\M}}
    }
    formatters {
        {name ocamlformat label ocamlformat exe {ocamlformat} nearRunner 1
         args {%C %F} output stdout config {.ocamlformat} configArg {--name %N}
         noConfigArg {--enable-outside-detected-project}
         groupRe {^File "|^ocamlformat:} warnRe {^Warning\M} errRe {^Error\M}}
        {name ocp-indent label ocp-indent exe {ocp-indent} nearRunner 1
         args {%F} output stdout}
    }
}
# tclint-enable line-length

# OxCaml é o compilador da Jane Street instalado como switch do opam (ex.:
# 5.2.0+ox): procura o toplevel no switch ativo ou em ~/.opam/*ox*.
proc qc::lang::ocaml::findExe {rn} {
    set opam [file join [::qc::homeDir] .opam]
    set pfx [expr {[info exists ::env(OPAM_SWITCH_PREFIX)] ? $::env(OPAM_SWITCH_PREFIX) : ""}]
    if {[dict get $rn name] eq "oxcaml"} {
        set cands [glob -nocomplain -directory $opam *ox*/bin/ocaml]
        if {[string match *ox* [file tail $pfx]]} {set cands [linsert $cands 0 $pfx/bin/ocaml]}
    } else {
        set p [auto_execok ocaml]
        if {$p ne ""} {return $p}
        set cands {}
        if {$pfx ne ""} {lappend cands $pfx/bin/ocaml}
        lappend cands $opam/default/bin/ocaml {*}[glob -nocomplain -directory $opam */bin/ocaml]
    }
    foreach c $cands {
        if {[file executable $c]} {return [list $c]}
    }
    return ""
}

# --- Shell -------------------------------------------------------------------

qc::language shell {
    name     Shell
    ext      {.sh .bash .zsh .ksh}
    comment  #
    indent   2
    indentAfter {(?:\m(?:then|do|else|in)|[\{\(]|\|\||&&|\||\\)\s*$}
    dedentChars "\}"
    tokens {
        comment {(?:^|[ \t;])(#[^\n]*)}
        string  {"(?:[^"\\]|\\.)*"?}
        string  {\$?'(?:[^'\\]|\\.)*'?}
        var     {\$(?:\{[^\}\n]*\}|[A-Za-z_][A-Za-z0-9_]*|[0-9#?$!@*-])}
        defname {^[ \t]*([A-Za-z_][A-Za-z0-9_]*)[ \t]*\(\)}
        number  {\m[0-9]+\M}
        option  {[ \t](--?[A-Za-z][-A-Za-z0-9_]*)}
        word    {[A-Za-z_][A-Za-z0-9_]*}
        brace   {[][(){}]}
    }
    words {
        keyword {
            if then else elif fi case esac for select while until do done in
            function time coproc return break continue exit local export
            readonly declare typeset unset shift source alias set trap eval exec
        }
        builtin {
            echo printf read cd pwd pushd popd test true false let mapfile
            readarray getopts wait kill jobs command type hash umask ulimit
        }
    }
    defWords {function}
    defPatterns {{^[ \t]*([A-Za-z_][A-Za-z0-9_]*)[ \t]*\(\)}}
    sub      { string {{^"} var {\$(?:\{[^\}\n]*\}|[A-Za-z_][A-Za-z0-9_]*|[0-9#?$!@*-])}} }
    runners {
        {name bash label bash exe {bash} args {%O %F %A} optsHint "-x   -e   -u   -o pipefail"}
        {name sh   label sh   exe {sh}   args {%O %F %A} optsHint "-x   -e"}
        {name zsh  label zsh  exe {zsh}  args {%O %F %A} optsHint "-x   -e"}
        {name dash label dash exe {dash} args {%O %F %A}}
    }
    errPatterns {{%F: line ([0-9]+):} {%F:([0-9]+):} {%F: ([0-9]+):}}
}

# --- Markdown --------------------------------------------------------------
# Sem interpretador: Ctrl+R mostra a pré-visualização (hook run) e
# Arquivo > Exportar para HTML gera a página (ver "Markdown" acima).

qc::language markdown {
    name     Markdown
    ext      {.md .markdown .mkd .mdown}
    comment  <!--
    commentEnd -->
    indent   2
    dedentChars ""
    autoPairs {() []}
    tokens {
        comment  {<!--(?:[^-]|-(?!->))*(?:-->)?}
        mdcode   {^ {0,3}```[^\n]*(?:\n(?! {0,3}```)[^\n]*)*(?:\n {0,3}```[^\n]*)?}
        mdcode   {^ {0,3}~~~[^\n]*(?:\n(?! {0,3}~~~)[^\n]*)*(?:\n {0,3}~~~[^\n]*)?}
        mdhead   {^ {0,3}#{1,6}(?:[ \t][^\n]*)?$}
        mdhead   {^ {0,3}(?:=+|-+)[ \t]*$}
        mdhr     {^ {0,3}(?:[*_][ \t]*){3,}$}
        mdmark   {^[ \t]*((?:>[ \t]?)+)}
        mdmark   {^[ \t]*((?:[-*+]|[0-9]+[.)])(?:[ \t]+\[[ xX]\])?)(?=[ \t])}
        mdcode   {``(?:[^`\n]|`(?!`))+``}
        mdcode   {`[^`\n]+`}
        mdstrong {\*\*(?![ \t])(?:[^*\n]|\*(?!\*))+\*\*}
        mdstrong {\m__(?![ \t])[^_\n]+__\M}
        mdem     {\*(?![ \t*])[^*\n]*[^*\s]\*|\*[^*\s]\*}
        mdem     {\m_(?![ \t_])[^_\n]*_\M}
        mddel    {~~[^~\n]+~~}
        mdlink   {!?\[[^\]\n]*\]\([^)\n]*\)}
        mdlink   {!?\[[^\]\n]*\]\[[^\]\n]*\]}
        mdlink   {^ {0,3}\[[^\]\n]+\]:[^\n]*}
        mdlink   {<(?:https?|mailto|ftp):[^>\s]*>}
        mdlink   {https?://[^\s<>()]+}
        mdhtml   {</?[A-Za-z][A-Za-z0-9-]*(?:\s[^<>\n]*)?/?>}
        escape   {\\[^\n]}
        brace    {\|}
    }
    styles {
        mdhead   {#cc7832 B}
        mdhr     {#808080 {}}
        mdmark   {#cc7832 {}}
        mdcode   {#6a8759 {}}
        mdstrong {#d4d4d4 B}
        mdem     {#a9b7c6 I}
        mddel    {#808080 {}}
        mdlink   {#589df6 {}}
        mdhtml   {#e8bf6a {}}
        brace    {#808080 {}}
    }
}

# Enter continua listas ("- ", "1. " -> "2. ", "- [ ] ") e citações ("> ");
# num item vazio, encerra a lista (apaga o marcador e não abre outra linha).
proc qc::lang::markdown::newlineIndent {} {
    set ed $::qc::ed
    set before [$ed get "insert linestart" insert]
    set after [string trim [$ed get insert "insert lineend"]]
    if {[regexp {^([ \t]*)(?:([-*+])|([0-9]+)([.)]))([ \t]+)(\[[ xX]\][ \t]+)?(.*)$} \
            $before -> ws bul num delim sp box rest]} {
        if {[string trim $rest] eq "" && $after eq ""} {
            $ed delete "insert linestart" insert
            return -code break
        }
        set mk [expr {$bul ne "" ? $bul : "[expr {[scan $num %d] + 1}]$delim"}]
        if {$box ne ""} {set box "\[ \] "}
        return "$ws$mk$sp$box"
    }
    if {[regexp {^([ \t]*(?:>[ \t]?)+)(.*)$} $before -> q rest]} {
        if {[string trim $rest] eq "" && $after eq ""} {
            $ed delete "insert linestart" insert
            return -code break
        }
        return $q
    }
    regexp {^[ \t]*} $before ws
    return $ws
}

# Ctrl+R: mostra (e atualiza) a pré-visualização.
proc qc::lang::markdown::run {selOnly} {
    set ::qc::cfg(mdpreview) 1
    ::qc::mdApply
    set ::qc::status "Pré-visualização atualizada (Arquivo > Exportar para HTML… gera a página)"
}

qc::template markdown "Documento" {# Título

Um parágrafo com **negrito**, *itálico*, `código` e um [link](https://example.com).

## Lista

- item
- [ ] tarefa
- [x] tarefa feita

1. primeiro
2. segundo

> Citação.

```tcl
proc soma {a b} { expr {$a + $b} }
```

| Coluna | Valor |
|--------|------:|
| a      |     1 |
| b      |     2 |
}

# ---------------------------------------------------------------------------

proc qc::main {argv} {
    variable langs
    variable cfg
    loadLanguageFiles
    loadCfg
    if {[info commands ::qc::lang::scheme::migrateCfg] ne ""} {
        catch {::qc::lang::scheme::migrateCfg}
    }
    set id ""
    set path ""
    for {set i 0} {$i < [llength $argv]} {incr i} {
        set a [lindex $argv $i]
        if {$a eq "-lang"} {
            set id [lindex $argv [incr i]]
        } else {
            set path $a
        }
    }
    applyTheme $cfg(theme)
    setupTheme
    buildUI
    set names {}
    foreach l $langs {lappend names [lget name $l]}
    .tb.lang configure -values $names
    if {$id eq "" && $path ne "" && [file isfile $path]} {set id [langForFile $path]}
    if {$id ne ""} {set id [langAlias $id]}
    if {$id eq "" || $id ni $langs} {set id [langAlias $cfg(lang)]}
    if {$id eq "" || $id ni $langs} {set id [lindex $langs 0]}
    setLang $id
    # pasta na linha de comando (também "Nova janela"): começa sem as abas
    # da última sessão, que eram de outra pasta
    set fromDir 0
    if {$path ne "" && [file isdirectory $path]} {
        set cfg(folder) [file normalize $path]
        set cfg(sidebar) 1
        set path ""
        set fromDir 1
    }
    if {$cfg(sidebar) && $cfg(folder) ne "" && [file isdirectory $cfg(folder)]} {
        openFolder $cfg(folder)
    } else {
        set cfg(sidebar) 0
    }
    if {$path ne ""} {
        openFile $path
    } elseif {$fromDir} {
        set ::qc::status ""
    } else {
        # reabre as abas da última sessão
        set cur $cfg(tabcur)
        foreach f $cfg(tabs) {
            if {[file isfile $f]} {openFile $f}
        }
        # a de pré-visualização volta como tal
        set w [tabForFile $cfg(tabpv)]
        if {$w ne ""} {
            set ::qc::TB($w,preview) 1
            drawTabs
        }
        # abas que estavam desacopladas
        foreach fl $cfg(floats) {
            lassign $fl f geom
            set w [tabForFile $f]
            if {$w ne ""} {catch {undock $w $geom}}
        }
        # aba que estava na divisão do editor
        if {[llength $cfg(split)] == 2} {
            lassign $cfg(split) f o
            set w [tabForFile $f]
            if {$w ne "" && [winfo parent $w] eq ".pw.ed"} {catch {splitTab $o $w}}
        }
        set w [tabForFile $cur]
        if {$w ne ""} {activateTab $w}
        set ::qc::status ""
    }
    applyTerminal
    set ::qc::watchBusy 0
    after 1000 qc::watchFiles
    foreach e $::qc::loadErrors {conAppend "Erro ao carregar linguagem: $e\n" stderr}
    focus $::qc::ed
    updateCursor
}

proc qc::langForFileAny {path} {
    set ext [string tolower [file extension $path]]
    foreach id $::qc::langs {
        if {$ext in [lget ext $id]} {return $id}
    }
    return ""
}

if {![info exists ::qc_nomain]} {
    qc::main $argv
}
