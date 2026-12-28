# Go -- destaque, execução (go run / go test), verificação (go vet),
# formatação (goimports ou gofmt), autocompletar de membros (com import
# automático de pacotes ainda não importados; Alt+Enter), dica com
# detalhes (campos de structs, métodos de tipos, documentação) e F12 para o
# código, inclusive da biblioteca padrão e dos módulos baixados.
#
# Tudo sem servidor de linguagem: as declarações são lidas por regex dos
# fontes (cache por arquivo/mtime). Os pacotes importados são achados em
#   $GOROOT/src/<caminho>          biblioteca padrão
#   <raiz do go.mod>/...           o próprio módulo (e vendor/)
#   replace => pasta local         do go.mod
#   $GOMODCACHE/<módulo>@<versão>  dependências (versão do require)
#
# Arquivo salvo: go run/go vet usam -overlay com o texto do editor, no
# pacote de verdade (os outros arquivos do pacote e o go.mod valem). Um
# arquivo _test.go roda com "go test -v". Sem salvar, roda só o arquivo.

# tclint-disable line-length
qc::language go {
    name       Go
    closeFormat indent
    ext        {.go}
    comment    //
    commentRe  {[ \t]//[^"`]*$}
    indent     4
    useTabs    1
    indentAfter {(?:[\{\(\[]|^[ \t]*(?:case\M[^\n]*|default[ \t]*):)[ \t]*$}
    dedentChars "\}\)\]"
    autoPairs  {() [] \{\} \"\" ``}
    rainbow    1
    tokens {
        directive {^//go:[^\n]*}
        comment   {//[^\n]*}
        comment   {/\*(?:[^*]|\*(?!/))*(?:\*/)?}
        string    {"(?:[^"\\\n]|\\.)*"?}
        string    {`[^`]*`?}
        string    {'(?:\\(?:x[0-9a-fA-F]{2}|u[0-9a-fA-F]{4}|U[0-9a-fA-F]{8}|[0-7]{3}|[^\n])|[^'\\\n])'}
        number    {\m(?:0[xX][0-9a-fA-F_]*(?:\.[0-9a-fA-F_]*)?(?:[pP][-+]?[0-9]+)?|0[bB][01_]+|0[oO][0-7_]+|[0-9][0-9_]*(?:\.[0-9_]*)?(?:[eE][-+]?[0-9_]+)?)i?\M}
        word      {[[:alpha:]_][[:alnum:]_]*}
        brace     {[][(){}]}
    }
    words {
        keyword {
            break case chan const continue default defer else fallthrough for
            func go goto if import interface map package range return select
            struct switch type var
        }
        type {
            any bool byte comparable complex64 complex128 error float32 float64
            int int8 int16 int32 int64 rune string uint uint8 uint16 uint32
            uint64 uintptr
        }
        constant { true false nil iota }
        builtin {
            append cap clear close complex copy delete imag len make max min new
            panic print println real recover
        }
    }
    sub { string {{^"} interp {%[-+# 0]*(?:[0-9]+|\*)?(?:\.(?:[0-9]+|\*)?)?[vTtbcdoOqxXUeEfFgGspw%]|\\(?:[abfnrtv\\'"]|x[0-9a-fA-F]{2}|u[0-9a-fA-F]{4}|U[0-9a-fA-F]{8}|[0-7]{3})}} }
    defPatterns {{^func[ \t]*(?:\([^)]*\)[ \t]*)?([[:alpha:]_][[:alnum:]_]*)}}
    runners {
        {name go label go exe {go} args {run %O %F %A} version {version}
         versionRe {go version go([0-9][^ \n]*)} optsHint "-race   -tags=x   -ldflags=-s"}
    }
    errPatterns {{%F:([0-9]+):([0-9]+)} {%F:([0-9]+)}}
    infoRe   {^exit status [0-9]+$}
    linters {
        {name vet label "go vet" useRunner 1 exe {go} args {vet %F}
         errPatterns {{%F:([0-9]+):([0-9]+)}} ignoreRe {^#} tag warn
         errRe {^vet: |: (?:undefined|declared and not used|syntax error|expected |cannot |missing |too many |not enough |invalid |imported and not used)}}
    }
    formatters {
        {name goimports label goimports exe {goimports} args {-srcdir %R %F} output stdout}
        {name gofmt label gofmt exe {gofmt} nearRunner 1 args {%F} output stdout}
    }
}
# tclint-enable line-length

qc::template go "Programa" {package main

import "fmt"

func main() {
	fmt.Println("Olá, Go @VERSION@")
}
}

qc::template go "Servidor HTTP" {package main

import (
	"fmt"
	"log"
	"net/http"
)

func main() {
	http.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		fmt.Fprintf(w, "Olá, %s\n", r.URL.Path)
	})
	log.Println("ouvindo em http://localhost:8080")
	log.Fatal(http.ListenAndServe(":8080", nil))
}
}

namespace eval qc::lang::go {
    variable ID {[[:alpha:]_][[:alnum:]_]*}
    variable PD ;# PD(<arquivo>) = {mtime definições}
    array set PD {}
    variable PN ;# PN(<pasta>) = nome do pacote
    array set PN {}
    variable GM ;# GM(<go.mod>) = {mtime módulo requires replaces}
    array set GM {}
    variable GW ;# GW(<go.work>) = {mtime uses replaces}
    array set GW {}
}

# --- ambiente ---------------------------------------------------------------

# GOROOT e GOMODCACHE (do "go env", com o .tcode-env; uma vez por
# .tcode-env). Aberto fora de um terminal (menu do sistema, atalho), o
# editor não tem as variáveis do .zshrc/.bashrc: um GOPATH definido só lá
# daria um cache de módulos que não existe, e F12 não acharia nada das
# dependências. Nesse caso (pasta do cache inexistente ou go fora do PATH)
# pergunta ao shell do usuário (login e interativo, que lê esses arquivos).
proc qc::lang::go::env {} {
    variable E
    set key [::qc::envFile [::qc::envDir]]
    if {[info exists E($key)]} {return $E($key)}
    set e [dict create GOROOT "" GOMODCACHE ""]
    set rn [::qc::currentRunner go]
    set exe [expr {$rn eq "" ? "" : [::qc::findExe $rn go]}]
    if {$exe ne "" && ![catch {
            ::qc::withEnv "" {exec {*}$exe env GOROOT GOMODCACHE 2>@1}
        } out]} {
        lassign [split $out \n] r m
        dict set e GOROOT [string trim $r]
        dict set e GOMODCACHE [string trim $m]
    }
    if {![file isdirectory [dict get $e GOMODCACHE]] || [dict get $e GOROOT] eq ""} {
        lassign [shellGoEnv] r m
        if {[dict get $e GOROOT] eq "" && $r ne ""} {dict set e GOROOT $r}
        if {[file isdirectory $m]} {dict set e GOMODCACHE $m}
    }
    if {[dict get $e GOROOT] eq "" && [info exists ::env(GOROOT)]} {
        dict set e GOROOT $::env(GOROOT)
    }
    if {[dict get $e GOMODCACHE] eq ""} {
        set gp [expr {[info exists ::env(GOPATH)] ? [lindex [split $::env(GOPATH) :] 0]
            : [file join [::qc::homeDir] go]}]
        dict set e GOMODCACHE [file join $gp pkg mod]
    }
    return [set E($key) $e]
}

# {GOROOT GOMODCACHE} segundo o shell do usuário ($SHELL -lic), ou {}.
# Uma vez por sessão; o texto que o .zshrc imprimir fica fora das marcas.
proc qc::lang::go::shellGoEnv {} {
    variable SHENV
    if {[info exists SHENV]} {return $SHENV}
    set SHENV {}
    if {$::tcl_platform(platform) eq "windows"} {return {}}
    set sh [expr {[info exists ::env(SHELL)] && $::env(SHELL) ne "" ? $::env(SHELL) : "sh"}]
    set cmd [list $sh -lic {printf '\036'; go env GOROOT GOMODCACHE; printf '\036'}]
    if {[auto_execok timeout] ne ""} {set cmd [linsert $cmd 0 timeout 10]}
    catch {exec {*}$cmd << "" 2>/dev/null} out
    if {[regexp {\036([^\036]*)\036} $out -> body]} {
        lassign [split [string trim $body] \n] r m
        set SHENV [list [string trim $r] [string trim $m]]
    }
    return $SHENV
}

# Linguagem > Diagnóstico do Go: mostra na saída o que o F12 e o completar
# usam (go encontrado, go env, cache de módulos, go.mod, onde cada import
# foi achado) e a resolução do nome no cursor, com o erro, se houver (o
# F12 o esconde e só diz "não encontrada"). Descarta os caches de ambiente,
# de go.mod e de pacotes antes, então serve também para recarregar.
proc qc::lang::go::diagnose {} {
    variable E
    variable SHENV
    variable GM
    variable PN
    variable GW
    array unset E
    array unset GW
    unset -nocomplain SHENV
    array unset GM
    array unset PN
    set out {}
    lappend out "=== Diagnóstico do Go ==="
    lappend out "arquivo: [expr {$::qc::file eq "" ? "(não salvo)" : $::qc::file}]"
    foreach v {GOPATH GOMODCACHE GOROOT GOFLAGS GO111MODULE SHELL} {
        lappend out "  \$$v (ambiente do editor): [expr {[info exists ::env($v)] ? $::env($v) : "(não definida)"}]"
    }
    set ef [::qc::envFile [::qc::envDir]]
    lappend out ".tcode-env: [expr {$ef eq "" ? "(nenhum)" : $ef}]"
    set rn [::qc::currentRunner go]
    set exe [expr {$rn eq "" ? "" : [::qc::findExe $rn go]}]
    lappend out "go: [expr {$exe eq "" ? "NÃO ENCONTRADO no PATH" : $exe}]"
    if {$exe ne ""} {
        if {[catch {::qc::withEnv "" {exec {*}$exe env GOROOT GOMODCACHE GOPATH 2>@1}} r]} {
            lappend out "  go env falhou: $r"
        } else {
            lassign [split $r \n] a b c
            lappend out "  go env: GOROOT=$a GOMODCACHE=$b GOPATH=$c"
        }
    }
    lassign [shellGoEnv] sr sm
    lappend out "shell ($::env(SHELL) -lic): GOROOT=$sr GOMODCACHE=$sm"
    set e [env]
    lappend out "usado: GOROOT = [dirOk [dict get $e GOROOT]]"
    lappend out "usado: GOMODCACHE = [dirOk [dict get $e GOMODCACHE]]"
    set gm [expr {$::qc::file eq "" ? "" : [::qc::findUp [file dirname $::qc::file] go.mod]}]
    if {$gm eq ""} {
        lappend out "go.mod: (nenhum acima do arquivo; módulos: versão mais nova no cache)"
    } else {
        lassign [goMod $gm] mod reqs reps
        lappend out "go.mod: $gm  (module $mod, [dict size $reqs] requires, [dict size $reps] replaces)"
    }
    set gw [expr {$::qc::file eq "" ? "" : [workFile [file dirname $::qc::file]]}]
    if {$gw eq ""} {
        lappend out "go.work: (nenhum)"
    } else {
        lassign [goWork $gw] uses wreps
        lappend out "go.work: $gw"
        foreach u $uses {
            lappend out "  use [dirOk $u]  (module [lindex [goMod [file join $u go.mod]] 0])"
        }
        dict for {m r} $wreps {
            lassign $r to tv
            set d [expr {[string match .* $to] || [file pathtype $to] eq "absolute"
                ? [file normalize [file join [file dirname $gw] $to]] : [modDir $to $tv]}]
            lappend out "  replace $m => [dirOk $d]"
        }
    }
    lappend out "imports:"
    if {[catch {ctxImports ""} imps]} {
        lappend out "  ERRO ao ler os imports: $imps"
        set imps {}
    }
    foreach {al path} $imps {
        if {[catch {pkgDir $path} d]} {
            lappend out "  $path  ERRO: $d"
            continue
        }
        if {$d ne ""} {
            lappend out "  $path -> $d"
            continue
        }
        set why ""
        if {$gm ne ""} {
            foreach m [dict keys $reqs] {
                if {$path eq $m || [string match $m/* $path]} {
                    set v [dict get $reqs $m]
                    set why "  (require $m $v: [modDir $m $v] não existe;\
                        falta go mod download?)"
                }
            }
        }
        lappend out "  $path -> NÃO ENCONTRADO$why"
    }
    # nome no cursor
    set wd [::qc::wordAt insert 1]
    if {[llength $wd]} {
        lassign $wd name a
        set before [exprBefore $a]
        lappend out "cursor: $name"
        if {[string index $before end] eq "."} {
            set ch [chain [string range $before 0 end-1]]
            if {[catch {evalChain $ch $a} v]} {
                lappend out "  antes do ponto: [join $ch] -> ERRO: $v"
            } else {
                lappend out "  antes do ponto: [join $ch] -> [expr {$v eq "" ? "tipo não identificado" : $v}]"
            }
        }
        if {[catch {defsAt $name $a} r]} {
            lappend out "  defsAt ERRO: $r"
            foreach l [lrange [split $::errorInfo \n] 0 12] {lappend out "    $l"}
        } elseif {$r eq "-"} {
            lappend out "  defsAt: nada (busca genérica no projeto)"
        } else {
            lappend out "  defsAt: [llength $r] definição(ões)"
            foreach d [lrange $r 0 9] {lappend out "    [lindex $d 0]  [lindex [split [lindex $d 5] \n] 0]"}
        }
    } else {
        lappend out "cursor: (nenhum nome; ponha o cursor num nome para testar o F12)"
    }
    ::qc::conAppend "[join $out \n]\n" info
}

proc qc::lang::go::dirOk {d} {
    if {$d eq ""} {return "(vazio)"}
    return [expr {[file isdirectory $d] ? "$d  ✓" : "$d  ✗ NÃO EXISTE"}]
}

# --- leitura das declarações --------------------------------------------------

# Nomes "a, b, c" a partir da coluna from: lista {nome coluna ...}.
proc qc::lang::go::names {line from} {
    variable ID
    set rest [string range $line $from end]
    if {![regexp -indices "^\[ \t\]*(${ID}(?:\[ \t\]*,\[ \t\]*$ID)*)" $rest -> r]} {return {}}
    set s [string range $rest {*}$r]
    set out {}
    foreach m [regexp -all -inline -indices $ID $s] {
        set n [string range $s {*}$m]
        if {$n eq "_"} {continue}
        lappend out $n [expr {$from + [lindex $r 0] + [lindex $m 0]}]
    }
    return $out
}

# Declarações do texto: lista {nome posição tipo dono}. tipo: func method
# type field imethod var const embed; dono: tipo do receptor (method), do
# struct (field) ou da interface (imethod). embed: tipo embutido num struct
# ou interface (nome = o tipo como escrito, ex.: *bufio.Reader).
proc qc::lang::go::scan {text} {
    variable ID
    variable scanText
    variable scanRes
    if {[info exists scanText] && $scanText eq $text} {return $scanRes}
    set out {}
    set off 0
    set depth 0 ;# chaves abertas
    set group "" ;# type/var/const ( ... )
    set gpar 0
    set ctx {} ;# {profundidade tipo dono} dos struct/interface abertos
    set inRaw 0
    set inCom 0
    foreach line [split $text \n] {
        set lo $off
        incr off [expr {[string length $line] + 1}]
        # c: a linha sem strings e comentários (para contar chaves)
        set c $line
        if {$inCom} {
            set k [string first */ $c]
            if {$k < 0} {continue}
            set c [string range $c $k+2 end]
            set inCom 0
        }
        if {$inRaw} {
            set k [string first ` $c]
            if {$k < 0} {continue}
            set c [string range $c $k+1 end]
            set inRaw 0
        }
        set c [regsub -all {"(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'|`[^`]*`|/\*(?:[^*]|\*(?!/))*\*/} $c {""}]
        set k [string first // $c]
        if {$k >= 0} {set c [string range $c 0 $k-1]}
        if {[set k [string first /* $c]] >= 0} {
            set c [string range $c 0 $k-1]
            set inCom 1
        }
        if {[set k [string first ` $c]] >= 0} {
            set c [string range $c 0 $k-1]
            set inRaw 1
        }
        set opens 0
        if {$depth == 0 && $group eq ""} {
            if {[regexp -indices "^func\[ \t\]*(?:\\(\[ \t\]*(?:$ID\[ \t\]+)?\\*?\[ \t\]*($ID)\[^)\]*\\)\[ \t\]*)?($ID)" \
                    $line -> rcv nm]} {
                set own [expr {[lindex $rcv 0] >= 0 ? [string range $line {*}$rcv] : ""}]
                lappend out [string range $line {*}$nm] [expr {$lo + [lindex $nm 0]}] \
                    [expr {$own eq "" ? "func" : "method"}] $own
            } elseif {[regexp -indices "^type\[ \t\]+($ID)" $line -> nm]} {
                set n [string range $line {*}$nm]
                lappend out $n [expr {$lo + [lindex $nm 0]}] type ""
                if {[regexp {\m(struct|interface)[ \t]*\{[ \t]*$} $c -> sk]} {
                    lappend ctx [list 1 $sk $n]
                }
            } elseif {[regexp {^(type|var|const)[ \t]*\(} $c -> g]} {
                set group $g
                set gpar 0
            } elseif {[regexp -indices {^(?:var|const)[ \t]+} $line m]} {
                set kd [expr {[string match v* $line] ? "var" : "const"}]
                foreach {n col} [names $line [expr {[lindex $m 1] + 1}]] {
                    lappend out $n [expr {$lo + $col}] $kd ""
                }
            }
        } elseif {$group ne "" && $depth == 0 && $gpar == 1} {
            if {$group eq "type"} {
                if {[regexp -indices "^\[ \t\]+($ID)" $line -> nm]} {
                    set n [string range $line {*}$nm]
                    lappend out $n [expr {$lo + [lindex $nm 0]}] type ""
                    if {[regexp {\m(struct|interface)[ \t]*\{[ \t]*$} $c -> sk]} {
                        lappend ctx [list 1 $sk $n]
                    }
                }
            } elseif {[regexp {^[ \t]+[[:alpha:]_]} $c]} {
                foreach {n col} [names $line 0] {
                    lappend out $n [expr {$lo + $col}] $group ""
                }
            }
        } elseif {[llength $ctx] && $depth == [lindex $ctx end 0]} {
            lassign [lindex $ctx end] - sk own
            if {[regexp -indices "^\[ \t\]+(\\*?(?:${ID}\\.)?$ID)\[ \t\]*(?:\"\"\[ \t\]*)?\$" $c -> em]} {
                lappend out [string range $c {*}$em] [expr {$lo + [lindex $em 0]}] embed $own
            } elseif {$sk eq "struct"} {
                if {[regexp "^\[ \t\]+${ID}(?:\[ \t\]*,\[ \t\]*$ID)*\[ \t\]+\[^ \t,\]" $c]} {
                    foreach {n col} [names $line 0] {
                        lappend out $n [expr {$lo + $col}] field $own
                    }
                }
            } elseif {[regexp -indices "^\[ \t\]+($ID)\[ \t\]*\\(" $line -> nm]} {
                lappend out [string range $line {*}$nm] [expr {$lo + [lindex $nm 0]}] imethod $own
            }
        }
        incr depth [expr {[regexp -all {\{} $c] - [regexp -all {\}} $c]}]
        if {$depth < 0} {set depth 0}
        if {$group ne ""} {
            incr gpar [expr {[regexp -all {\(} $c] - [regexp -all {\)} $c]}]
            if {$gpar <= 0} {set group ""}
        }
        while {[llength $ctx] && $depth < [lindex $ctx end 0]} {
            set ctx [lrange $ctx 0 end-1]
        }
    }
    set scanText $text
    set scanRes $out
    return $out
}

# hook defsExtra: tudo o que a regex de "func" não pega.
proc qc::lang::go::defsExtra {text} {
    set out {}
    foreach {n pos kd own} [scan $text] {
        if {$kd ni {func method embed}} {lappend out $n $pos}
    }
    return $out
}

# Definições do texto no formato de qc::defsIn, mais tipo e dono no fim.
proc qc::lang::go::defsK {text} {
    set kinds [dict create]
    foreach {n pos kd own} [scan $text] {dict set kinds $pos [list $kd $own]}
    set starts {0}
    foreach r [regexp -all -inline -indices \n $text] {
        lappend starts [expr {[lindex $r 0] + 1}]
    }
    set out {}
    foreach d [::qc::defsIn $text go] {
        set pos [expr {[lindex $starts [lindex $d 1]-1] + [lindex $d 2]}]
        set ko [expr {[dict exists $kinds $pos] ? [dict get $kinds $pos] : {func {}}}]
        lappend out [list {*}$d {*}$ko]
    }
    return $out
}

# Arquivos de outro sistema/arquitetura (x_windows.go, y_arm64.go...) ficam
# de fora: duplicariam as definições.
namespace eval qc::lang::go {
    variable OSES {aix android darwin dragonfly freebsd hurd illumos ios js linux
        nacl netbsd openbsd plan9 solaris wasip1 windows zos}
    variable ARCHS {386 amd64 amd64p32 arm arm64 arm64be armbe loong64 mips mips64
        mips64le mips64p32 mips64p32le mipsle ppc ppc64 ppc64le riscv riscv64 s390
        s390x sparc sparc64 wasm}
}

proc qc::lang::go::fileOk {f} {
    variable OSES
    variable ARCHS
    set parts [split [file rootname [file tail $f]] _]
    if {[lindex $parts end] eq "test"} {set parts [lrange $parts 0 end-1]}
    set os [string tolower $::tcl_platform(os)]
    if {[string match win* $os]} {set os windows}
    set arch [expr {$::tcl_platform(machine) in {x86_64 amd64} ? "amd64"
        : $::tcl_platform(machine) in {aarch64 arm64} ? "arm64" : $::tcl_platform(machine)}]
    set n [llength $parts]
    if {$n >= 2 && [lindex $parts end] in $ARCHS} {
        if {[lindex $parts end] ne $arch} {return 0}
        set parts [lrange $parts 0 end-1]
        incr n -1
    }
    if {$n >= 2 && [lindex $parts end] in $OSES && [lindex $parts end] ne $os} {return 0}
    return 1
}

# Informações de um texto: definições (formato de qc::findDefs + tipo e
# dono), embutidos {dono tipo ...} e imports {apelido caminho ...}.
proc qc::lang::go::textInfo {text f w} {
    set emb {}
    foreach {n pos kd own} [scan $text] {
        if {$kd eq "embed"} {lappend emb $own $n}
    }
    return [dict create defs [lmap d [defsK $text] {list $f $w {*}$d}] \
        embeds $emb imports [imports $text]]
}

# Informações de um arquivo: aba aberta (texto do editor, cache pelo
# texto) ou do disco (cache por mtime).
proc qc::lang::go::fileInfo {f} {
    variable PD
    variable LIVE
    set w [::qc::tabForFile $f]
    if {$w ne ""} {
        set text [$w get 1.0 end-1c]
        if {![info exists LIVE($w)] || [lindex $LIVE($w) 0] ne $text} {
            set LIVE($w) [list $text [textInfo $text $f $w]]
        }
        return [lindex $LIVE($w) 1]
    }
    if {[catch {file mtime $f} mt]} {return {defs {} embeds {} imports {}}}
    if {![info exists PD($f)] || [lindex $PD($f) 0] != $mt} {
        if {[catch {::qc::readFile $f} data]} {return {defs {} embeds {} imports {}}}
        set PD($f) [list $mt [textInfo $data $f ""]]
    }
    return [lindex $PD($f) 1]
}

# Informações do editor ativo quando ele não é um arquivo .go salvo.
proc qc::lang::go::bufInfo {} {
    variable LIVE
    set w $::qc::ed
    set text [$w get 1.0 end-1c]
    if {![info exists LIVE($w)] || [lindex $LIVE($w) 0] ne $text} {
        set LIVE($w) [list $text [textInfo $text "" $w]]
    }
    return [lindex $LIVE($w) 1]
}

proc qc::lang::go::fileDefs {f} {
    return [dict get [fileInfo $f] defs]
}

proc qc::lang::go::pkgFiles {dir {tests 0}} {
    lmap f [lsort [glob -nocomplain -directory $dir -types f *.go]] {
        if {(!$tests && [string match *_test.go $f]) || ![fileOk $f]} {continue}
        set f
    }
}

# Definições de um pacote (pasta), sem os _test.go (a menos de tests=1).
# dir "" = o editor ativo não salvo.
proc qc::lang::go::pkgDefs {dir {tests 0}} {
    if {$dir eq ""} {return [dict get [bufInfo] defs]}
    if {[curSaved] && $dir eq [file dirname $::qc::file]} {
        set tests [string match *_test.go $::qc::file]
    }
    set out {}
    foreach f [pkgFiles $dir $tests] {lappend out {*}[fileDefs $f]}
    return $out
}

proc qc::lang::go::curSaved {} {
    set f $::qc::file
    return [expr {$f ne "" && [string tolower [file extension $f]] eq ".go"}]
}

# Pasta do pacote do editor ativo ("" = não salvo).
proc qc::lang::go::curDir {} {
    return [expr {[curSaved] ? [file dirname $::qc::file] : ""}]
}

# Definições do pacote do editor ativo.
proc qc::lang::go::curDefs {} {
    return [pkgDefs [curDir]]
}

# --- pacotes importados ------------------------------------------------------

# Imports do texto: lista {apelido caminho} (apelido "" = nome do pacote).
proc qc::lang::go::imports {text} {
    set out {}
    set specs {}
    foreach {- body} [regexp -all -inline {(?:^|\n)import[ \t]*\(([^)]*)\)} $text] {
        lappend specs {*}[split $body \n]
    }
    foreach {m} [regexp -all -inline {(?:^|\n)import[ \t]+[^(\n][^\n]*} $text] {
        lappend specs [regsub {^\n?import[ \t]+} $m ""]
    }
    foreach s $specs {
        if {[regexp {^[ \t]*(?:([[:alpha:]_.][[:alnum:]_]*)[ \t]+)?"([^"]+)"} $s -> a p]} {
            if {$a in {_ .}} {continue}
            lappend out $a $p
        }
    }
    return $out
}

# Nome provável do pacote pelo caminho (yaml.v3 -> yaml, go-isatty -> isatty).
proc qc::lang::go::guessName {path} {
    set parts [split $path /]
    set last [lindex $parts end]
    if {[regexp {^v[0-9]+$} $last] && [llength $parts] > 1} {set last [lindex $parts end-1]}
    regsub {\.v[0-9]+$} $last "" last
    regsub {^go-} $last "" last
    regsub {[-.]go$} $last "" last
    return [string map {- _ . _} $last]
}

# Nome do pacote de uma pasta (cláusula "package" de um arquivo dela).
proc qc::lang::go::pkgName {dir} {
    variable PN
    if {[info exists PN($dir)]} {return $PN($dir)}
    set name ""
    foreach f [lsort [glob -nocomplain -directory $dir -types f *.go]] {
        if {[string match *_test.go $f] || [catch {::qc::readFile $f} data]} {continue}
        if {[regexp -line {^package[ \t]+([[:alnum:]_]+)} $data -> name]} {break}
    }
    set PN($dir) $name
    return $name
}

# go.mod: {módulo requires replaces} (requires: módulo -> versão; replaces:
# módulo -> {destino versão}).
proc qc::lang::go::goMod {gm} {
    variable GM
    if {[catch {file mtime $gm} mt]} {return {}}
    if {[info exists GM($gm)] && [lindex $GM($gm) 0] == $mt} {return [lrange $GM($gm) 1 end]}
    set mod ""
    set reqs [dict create]
    set reps [dict create]
    if {![catch {::qc::readFile $gm} data]} {
        set blk ""
        foreach line [split $data \n] {
            set line [string trim [regsub {//.*$} $line ""]]
            if {$line eq ""} {continue}
            if {$blk ne ""} {
                if {$line eq ")"} {set blk ""; continue}
                set line "$blk $line"
            } elseif {[regexp {^(require|replace)[ \t]*\($} $line -> blk]} {
                continue
            }
            if {[regexp {^module[ \t]+"?([^" \t]+)} $line -> mod]} {
            } elseif {[regexp {^require[ \t]+(\S+)[ \t]+(\S+)} $line -> m v]} {
                dict set reqs $m $v
            } elseif {[regexp {^replace[ \t]+(\S+)(?:[ \t]+\S+)?[ \t]*=>[ \t]*(\S+)(?:[ \t]+(\S+))?} \
                    $line -> m to tv]} {
                dict set reps $m [list $to $tv]
            }
        }
    }
    set GM($gm) [list $mt $mod $reqs $reps]
    return [list $mod $reqs $reps]
}

# Caminho no cache de módulos (maiúsculas viram !minúsculas).
proc qc::lang::go::modEscape {p} {
    return [regsub -all {[A-Z]} $p {!&}] ;# a minúscula vem abaixo
}

proc qc::lang::go::modDir {m v} {
    set e [string tolower [modEscape $m]]
    return [file join [dict get [env] GOMODCACHE] $e@$v]
}

# Pasta do pacote de import path (ou ""), visto do arquivo from (go.work e
# go.mod acima dele; padrão: o do editor). O go.work (workspace) vem antes
# do go.mod, como no go: os módulos do "use" e os "replace" dele.
proc qc::lang::go::pkgDir {path {from ""}} {
    variable lastWork
    set gr [dict get [env] GOROOT]
    set first [lindex [split $path /] 0]
    if {$gr ne "" && [string first . $first] < 0} {
        foreach d [list [file join $gr src $path] [file join $gr src vendor $path]] {
            if {[file isdirectory $d]} {return $d}
        }
    }
    if {$from eq ""} {set from $::qc::file}
    set srcs {}
    if {$from ne ""} {lappend srcs [file dirname $from]}
    if {$::qc::file ne "" && $::qc::file ne $from} {lappend srcs [file dirname $::qc::file]}
    foreach dir $srcs {
        set gw [workFile $dir]
        if {$gw ne ""} {
            set lastWork $gw
            set d [pkgDirWork $gw $path]
            if {$d ne ""} {return $d}
        }
        set gm [::qc::findUp $dir go.mod]
        if {$gm eq ""} {continue}
        set d [pkgDirIn $gm $path]
        if {$d ne ""} {return $d}
    }
    # arquivo fora do workspace (ex.: aberto pelo F12 numa dependência):
    # o go.work da pasta aberta e o último usado
    set gws {}
    if {$::qc::cfg(folder) ne ""} {lappend gws [workFile $::qc::cfg(folder)]}
    if {[info exists lastWork]} {lappend gws $lastWork}
    foreach gw $gws {
        if {$gw eq ""} {continue}
        set d [pkgDirWork $gw $path]
        if {$d ne ""} {return $d}
    }
    # sem go.mod que resolva: a versão mais nova no cache de módulos
    set parts [split $path /]
    for {set n [llength $parts]} {$n >= 2} {incr n -1} {
        set m [join [lrange $parts 0 $n-1] /]
        set cands [glob -nocomplain -types d [modDir $m *]]
        if {![llength $cands]} {continue}
        set d [file join [lindex [lsort -dictionary $cands] end] {*}[lrange $parts $n end]]
        if {[file isdirectory $d]} {return $d}
    }
    return ""
}

# go.work que vale para a pasta dir: $GOWORK (off desliga) ou o primeiro
# acima dela; "" se nenhum.
proc qc::lang::go::workFile {dir} {
    if {[info exists ::env(GOWORK)] && $::env(GOWORK) ne ""} {
        if {$::env(GOWORK) eq "off"} {return ""}
        return [expr {[file isfile $::env(GOWORK)] ? $::env(GOWORK) : ""}]
    }
    return [::qc::findUp $dir go.work]
}

# go.work: {uses replaces}; uses: pastas absolutas dos módulos; replaces:
# módulo -> {destino versão}, como em goMod (destino local relativo ao
# go.work).
proc qc::lang::go::goWork {gw} {
    variable GW
    if {[catch {file mtime $gw} mt]} {return {}}
    if {[info exists GW($gw)] && [lindex $GW($gw) 0] == $mt} {return [lrange $GW($gw) 1 end]}
    set root [file dirname $gw]
    set uses {}
    set reps [dict create]
    if {![catch {::qc::readFile $gw} data]} {
        set blk ""
        foreach line [split $data \n] {
            set line [string trim [regsub {//.*$} $line ""]]
            if {$line eq ""} {continue}
            if {$blk ne ""} {
                if {$line eq ")"} {set blk ""; continue}
                set line "$blk $line"
            } elseif {[regexp {^(use|replace)[ \t]*\($} $line -> blk]} {
                continue
            }
            if {[regexp {^use[ \t]+"?([^"]+?)"?$} $line -> u]} {
                lappend uses [file normalize [file join $root $u]]
            } elseif {[regexp {^replace[ \t]+(\S+)(?:[ \t]+\S+)?[ \t]*=>[ \t]*(\S+)(?:[ \t]+(\S+))?} \
                    $line -> m to tv]} {
                dict set reps $m [list $to $tv]
            }
        }
    }
    set GW($gw) [list $mt $uses $reps]
    return [list $uses $reps]
}

# Pasta do pacote path pelo workspace gw (módulos do use, depois replace).
proc qc::lang::go::pkgDirWork {gw path} {
    set root [file dirname $gw]
    lassign [goWork $gw] uses reps
    set best ""
    set bestDir ""
    foreach u $uses {
        set mod [lindex [goMod [file join $u go.mod]] 0]
        if {$mod ne "" && ($path eq $mod || [string match $mod/* $path])
            && [string length $mod] > [string length $best]} {
            set best $mod
            set bestDir $u
        }
    }
    if {$best ne ""} {
        set d [file join $bestDir {*}[split [string trimleft \
            [string range $path [string length $best] end] /] /]]
        if {[file isdirectory $d]} {return $d}
    }
    set best ""
    foreach m [dict keys $reps] {
        if {($path eq $m || [string match $m/* $path])
            && [string length $m] > [string length $best]} {set best $m}
    }
    if {$best eq ""} {return ""}
    set rest [split [string trimleft [string range $path [string length $best] end] /] /]
    lassign [dict get $reps $best] to tv
    if {[string match .* $to] || [file pathtype $to] eq "absolute"} {
        set d [file join $root $to {*}$rest]
    } elseif {$tv ne ""} {
        set d [file join [modDir $to $tv] {*}$rest]
    } else {
        return ""
    }
    return [expr {[file isdirectory $d] ? [file normalize $d] : ""}]
}

proc qc::lang::go::pkgDirIn {gm path} {
    set root [file dirname $gm]
    lassign [goMod $gm] mod reqs reps
    if {$mod ne "" && ($path eq $mod || [string match $mod/* $path])} {
        set d [file join $root {*}[split [string range $path [string length $mod] end] /]]
        if {[file isdirectory $d]} {return $d}
    }
    set d [file join $root vendor $path]
    if {[file isdirectory $d]} {return $d}
    # módulo de maior prefixo, nos replaces e depois nos requires
    foreach which {reps reqs} {
        set src [set $which]
        set best ""
        foreach m [dict keys $src] {
            if {($path eq $m || [string match $m/* $path])
                && [string length $m] > [string length $best]} {set best $m}
        }
        if {$best eq ""} {continue}
        set rest [split [string trimleft [string range $path [string length $best] end] /] /]
        if {$which eq "reps"} {
            lassign [dict get $reps $best] to tv
            if {[string match .* $to] || [file pathtype $to] eq "absolute"} {
                set d [file join $root $to {*}$rest]
            } elseif {$tv ne ""} {
                set d [file join [modDir $to $tv] {*}$rest]
            } else {
                continue
            }
        } else {
            set d [file join [modDir $best [dict get $reqs $best]] {*}$rest]
        }
        if {[file isdirectory $d]} {return [file normalize $d]}
    }
    return ""
}

# Imports e arquivo de referência de um contexto (arquivo; "" = editor).
proc qc::lang::go::ctxImports {ctx} {
    if {$ctx eq ""} {
        if {[curSaved]} {return [dict get [fileInfo $::qc::file] imports]}
        return [dict get [bufInfo] imports]
    }
    return [dict get [fileInfo $ctx] imports]
}

# Pasta do pacote importado com o apelido q no contexto ctx (arquivo; ""
# = editor ativo), ou "".
proc qc::lang::go::aliasDir {q {ctx ""}} {
    set from [expr {$ctx eq "" ? $::qc::file : $ctx}]
    set later {}
    foreach {a p} [ctxImports $ctx] {
        if {$a eq $q} {return [pkgDir $p $from]}
        if {$a eq ""} {
            if {[guessName $p] eq $q} {
                set d [pkgDir $p $from]
                if {$d ne "" && [pkgName $d] in [list $q ""]} {return $d}
            } else {
                lappend later $p
            }
        }
    }
    # nome do pacote diferente do fim do caminho
    foreach p $later {
        set d [pkgDir $p $from]
        if {$d ne "" && [pkgName $d] eq $q} {return $d}
    }
    return ""
}

# --- tipos (aproximado) ------------------------------------------------------
# Um tipo é {pasta Nome} (pasta "" = pacote do editor não salvo); um
# pacote é {pkg pasta}. O contexto de um texto de tipo (para resolver
# "url.URL") é o arquivo onde ele aparece.

namespace eval qc::lang::go {
    variable BASIC {any bool byte comparable complex64 complex128 error float32
        float64 int int8 int16 int32 int64 rune string uint uint8 uint16 uint32
        uint64 uintptr}
}

# Pasta do contexto ("" = editor ativo).
proc qc::lang::go::ctxDir {ctx} {
    return [expr {$ctx eq "" ? [curDir] : [file dirname $ctx]}]
}

# Texto de tipo -> {pasta Nome}, ou "" (básico, slice, map, func...).
proc qc::lang::go::resolveType {ts ctx} {
    variable ID
    variable BASIC
    set ts [string trim $ts]
    regsub {^[*&]+} $ts "" ts
    regsub {^\.\.\.} $ts "" ts
    regsub {^[*&]+} $ts "" ts
    if {[regexp "^($ID)\\.($ID)(?:\\\[.*)?\$" $ts -> pkg name]} {
        set dir [aliasDir $pkg $ctx]
        if {$dir eq ""} {return ""}
        return [list $dir $name]
    }
    if {[regexp "^($ID)(?:\\\[.*)?\$" $ts -> name]} {
        if {$name in $BASIC} {return ""}
        return [list [ctxDir $ctx] $name]
    }
    return ""
}

# Tipo de retorno (o primeiro) da assinatura de uma função, como texto.
proc qc::lang::go::resultType {sig} {
    variable ID
    set s [join [split $sig \n] " "]
    if {![regexp -indices "^\[ \t\]*(?:func\[ \t\]*)?(?:\\(\[^)\]*\\)\[ \t\]*)?$ID\[ \t\]*(?:\\\[\[^\]\]*\\\])?\[ \t\]*\\(" $s m]} {
        return ""
    }
    set i [lindex $m 1]
    set depth 1
    set n [string length $s]
    while {[incr i] < $n && $depth > 0} {
        switch -- [string index $s $i] {
            ( {incr depth}
            ) {incr depth -1}
        }
    }
    set rest [string trimleft [string range $s $i end]]
    if {[string index $rest 0] eq "("} {
        set rest [string range $rest 1 end]
        # resultados com nome: (n int, err error) / (r *Response, err error)
        regexp "^\[ \t\]*$ID\[ \t\]+(\[^ \t,)\].*)\$" $rest -> rest
    }
    if {[regexp "^\[ \t\]*(\\*?(?:$ID\\.)?$ID)" $rest -> t]} {
        if {$t in {func map chan struct interface}} {return ""}
        return $t
    }
    return ""
}

# Tipo (texto) de um item: campo, método/função (retorno), var com tipo.
proc qc::lang::go::itemTypeText {d} {
    variable ID
    set kind [lindex $d 9]
    set sig [lindex $d 5]
    set first [lindex [split $sig \n] 0]
    switch -- $kind {
        field {
            if {[regexp "^\[ \t\]*${ID}(?:\[ \t\]*,\[ \t\]*$ID)*\[ \t\]+(\[^ \t`/\]+)" $first -> t]} {
                return $t
            }
        }
        func - method - imethod {return [resultType $sig]}
        var {
            if {[regexp "^\[ \t\]*(?:var\[ \t\]+)?${ID}(?:\[ \t\]*,\[ \t\]*$ID)*\[ \t\]+(\\*?(?:$ID\\.)?$ID)" $first -> t]
                && $t ne "="} {
                return $t
            }
            if {[regexp "=\[ \t\]*&?((?:$ID\\.)?$ID)\[ \t\]*\\\{" $first -> t]} {return $t}
        }
    }
    return ""
}

# Tipo ({pasta Nome}) de um item.
proc qc::lang::go::itemType {d} {
    if {[lindex $d 9] eq "type"} {
        set f [lindex $d 0]
        return [list [expr {$f eq "" ? "" : [file dirname $f]}] [lindex $d 2]]
    }
    set t [itemTypeText $d]
    if {$t eq ""} {return ""}
    return [resolveType $t [lindex $d 0]]
}

# Campos e métodos do tipo ref, com os promovidos dos tipos embutidos (até
# 4 níveis). Os promovidos levam o tipo de origem no fim do item.
proc qc::lang::go::members {ref {depth 0} {seen {}}} {
    lassign $ref dir tn
    if {$depth > 4 || "$dir|$tn" in $seen} {return {}}
    lappend seen "$dir|$tn"
    set out {}
    set names {}
    foreach d [pkgDefs $dir] {
        if {[lindex $d 10] eq $tn && [lindex $d 9] in {method field imethod}} {
            lappend out $d
            dict set names [lindex $d 2] 1
        }
    }
    # embutidos: procurados nos arquivos do pacote
    set files [expr {$dir eq "" ? [list ""] : [pkgFiles $dir]}]
    foreach f $files {
        set info [expr {$f eq "" ? [bufInfo] : [fileInfo $f]}]
        foreach {own et} [dict get $info embeds] {
            if {$own ne $tn} {continue}
            set r2 [resolveType $et $f]
            if {$r2 eq ""} {continue}
            set via [regsub {^\*} $et ""]
            foreach d [members $r2 [expr {$depth + 1}] $seen] {
                if {[dict exists $names [lindex $d 2]]} {continue}
                dict set names [lindex $d 2] 1
                if {[llength $d] < 12} {lappend d $via}
                lappend out $d
            }
        }
    }
    return $out
}

# Expressão antes da posição: "a.b(x).c" -> {{a 0} {b 1} {c 0}}. "" se não
# der para ler (índices, literais...).
proc qc::lang::go::chain {s} {
    set s [string trimright $s]
    set segs {}
    set i [expr {[string length $s] - 1}]
    while {$i >= 0} {
        set call 0
        if {[string index $s $i] eq ")"} {
            set depth 0
            while {$i >= 0} {
                set ch [string index $s $i]
                if {$ch eq ")"} {incr depth}
                if {$ch eq "("} {incr depth -1}
                incr i -1
                if {$depth == 0} {break}
            }
            if {$depth != 0} {return {}}
            set call 1
        }
        if {![regexp {([[:alpha:]_][[:alnum:]_]*)$} [string range $s 0 $i] -> name]} {return {}}
        set segs [linsert $segs 0 [list $name $call]]
        incr i -[string length $name]
        if {$i >= 0 && [string index $s $i] eq "."} {
            incr i -1
        } else {
            break
        }
    }
    return $segs
}

# Valor da expressão (lista de chain) no ponto at do editor: {pkg pasta},
# {type pasta Nome} ou "".
proc qc::lang::go::evalChain {segs at {depth 0}} {
    variable BASIC
    if {![llength $segs] || $depth > 5} {return ""}
    lassign [lindex $segs 0] head call
    set cur ""
    if {!$call} {
        set dir [aliasDir $head]
        if {$dir ne ""} {
            set cur [list pkg $dir]
        } else {
            set cur [varType $head $at $depth]
        }
    } else {
        # f(...) do pacote atual, conversão T(x) ou new(T)
        foreach d [curDefs] {
            if {[lindex $d 2] ne $head} {continue}
            if {[lindex $d 9] eq "func"} {
                set r [resolveType [resultType [lindex $d 5]] [lindex $d 0]]
                if {$r ne ""} {set cur [list type {*}$r]}
                break
            }
            if {[lindex $d 9] eq "type"} {
                set cur [list type {*}[itemType $d]]
                break
            }
        }
    }
    foreach seg [lrange $segs 1 end] {
        if {$cur eq ""} {return ""}
        lassign $seg name call
        set next ""
        if {[lindex $cur 0] eq "pkg"} {
            foreach d [pkgDefs [lindex $cur 1]] {
                if {[lindex $d 2] eq $name && [lindex $d 9] in {func type var}} {
                    set r [itemType $d]
                    if {$r ne ""} {set next [list type {*}$r]}
                    break
                }
            }
        } else {
            foreach d [members [lrange $cur 1 2]] {
                if {[lindex $d 2] eq $name} {
                    set r [itemType $d]
                    if {$r ne ""} {set next [list type {*}$r]}
                    break
                }
            }
        }
        set cur $next
    }
    return $cur
}

# Tipo da variável q no ponto at: receptor, parâmetro, var, x := T{} /
# &T{}, new(T), x := expr(...) (tipo de retorno), var do pacote.
proc qc::lang::go::varType {q at depth} {
    variable ID
    if {![regexp "^$ID\$" $q]} {return ""}
    set before [$::qc::ed get 1.0 $at]
    set fs [string last "\nfunc" $before]
    set body [string range $before [expr {$fs + 1}] end]
    set ty "(\\*?(?:$ID\\.)?$ID)"
    set more "(?:\[ \t\]*,\[ \t\]*$ID)*"
    set prev "(?:$ID\[ \t\]*,\[ \t\]*)*"
    set expr "((?:${ID}(?:\\(\[^()\]*\\))?\\.)*$ID)"
    set pats [list \
        "^func\[ \t\]*\\(\[ \t\]*$q\[ \t\]+$ty" type \
        "\[(,\]\[ \t\n\]*$prev$q$more\[ \t\]+(?:\\.\\.\\.)?$ty\[ \t\]*\[,)\]" type \
        "\\mvar\[ \t\]+$q$more\[ \t\]+$ty" type \
        "\\m$q$more\[ \t\]*:?=\[ \t\]*&?$ty\[ \t\]*\\\{" type \
        "\\m$q\[ \t\]*:?=\[ \t\]*new\\(\[ \t\]*$ty\[ \t\]*\\)" type \
        "\\m$q$more\[ \t\]*:?=\[ \t\]*$expr\[ \t\]*\\(" call \
        "\\m$q\[ \t\]*:?=\[ \t\]*$expr\[ \t\]*(?:\$|\[;\n\])" value]
    set best -1
    set res ""
    foreach {re how} $pats {
        foreach {m g} [regexp -all -inline -indices -- $re $body] {
            if {[lindex $m 0] > $best} {
                set best [lindex $m 0]
                set res [list $how [string range $body {*}$g]]
            }
        }
    }
    if {$res ne ""} {
        lassign $res how t
        if {$how eq "type"} {
            set r [resolveType $t ""]
            return [expr {$r eq "" ? "" : [list type {*}$r]}]
        }
        if {$how eq "call" && $t in {make len append cap}} {return ""}
        set segs [chain $t]
        if {![llength $segs]} {return ""}
        if {$how eq "call"} {lset segs end 1 1}
        return [evalChain $segs $at [expr {$depth + 1}]]
    }
    # variável do pacote
    foreach d [curDefs] {
        if {[lindex $d 2] eq $q && [lindex $d 9] eq "var"} {
            set r [itemType $d]
            return [expr {$r eq "" ? "" : [list type {*}$r]}]
        }
    }
    return ""
}

# --- hooks do editor ----------------------------------------------------------

# Destaque: nome declarado depois de "func", "func (r T)" e "type".
proc qc::lang::go::wordTag {word tag txt a} {
    if {$tag ne ""} {return $tag}
    set p [expr {$a - 1}]
    while {$p >= 0 && [string index $txt $p] in {" " "\t"}} {incr p -1}
    switch -- [string index $txt $p] {
        c - e {
            set kw [string range $txt [expr {$p - 3}] $p]
            if {$kw ni {func type}} {return ""}
            set b [string index $txt [expr {$p - 4}]]
            if {$p < 4 || $b in {"" "\n" " " "\t" "("}} {return defname}
        }
        ) {
            set ls [string last \n $txt $p]
            if {[regexp {^[ \t]*func[ \t]*\([^()]*\)$} [string range $txt [expr {$ls + 1}] $p]]} {
                return defname
            }
        }
    }
    return ""
}

# Assinatura de struct/interface: o corpo até a chave que fecha.
proc qc::lang::go::sigMore {lines L col sig E} {
    set line [lindex $lines $L]
    if {![regexp {\m(?:struct|interface)[ \t]*\{[ \t]*(?://.*)?$} $line]} {
        return [list $sig $E]
    }
    regexp {^[ \t]*} $line base
    set bl [string length $base]
    set depth 1
    set out [list $sig]
    set k $L
    while {$depth > 0 && [incr k] < [llength $lines]} {
        set ln [lindex $lines $k]
        set c [regsub -all {"(?:[^"\\]|\\.)*"|`[^`]*`|//.*$} $ln ""]
        incr depth [expr {[regexp -all {\{} $c] - [regexp -all {\}} $c]}]
        if {[llength $out] <= 40} {
            if {[string range $ln 0 $bl-1] eq $base} {set ln [string range $ln $bl end]}
            lappend out [string map {\t "    "} [string trimright $ln]]
        }
    }
    if {[llength $out] > 41} {lappend out "    …"}
    return [list [join $out \n] $k]
}

# Itens da biblioteca "builtin" (len, append, error...).
proc qc::lang::go::builtinDefs {name} {
    set gr [dict get [env] GOROOT]
    if {$gr eq ""} {return {}}
    set f [file join $gr src builtin builtin.go]
    if {![file isfile $f]} {return {}}
    return [lmap d [fileDefs $f] {if {[lindex $d 2] ne $name} {continue}; set d}]
}

# Documentação de um pacote: o "package x" com o comentário acima
# (de preferência no doc.go).
proc qc::lang::go::pkgItem {dir name} {
    set fs [lsort [glob -nocomplain -directory $dir -types f *.go]]
    set doc [file join $dir doc.go]
    if {$doc in $fs} {set fs [linsert [lsearch -all -inline -not -exact $fs $doc] 0 $doc]}
    set first ""
    foreach f $fs {
        if {[string match *_test.go $f] || [catch {::qc::readFile $f} data]} {continue}
        set lines [split $data \n]
        set L [lsearch -regexp $lines {^package[ \t]}]
        if {$L < 0} {continue}
        set item [list $f "" $name [expr {$L + 1}] 0 [lindex $lines $L] \
            [pkgDoc $lines $L] {} $name package ""]
        if {[llength [lindex $item 6]]} {return $item}
        if {$first eq ""} {set first $item}
    }
    return $first
}

# Começo do comentário logo acima da linha L (// ou /* */), até 12 linhas.
proc qc::lang::go::pkgDoc {lines L} {
    set k [expr {$L - 1}]
    set t [string trim [lindex $lines $k]]
    set doc {}
    if {[string match *\*/ $t]} {
        while {$k >= 0 && ![string match /\** [string trim [lindex $lines $k]]]} {incr k -1}
        foreach ln [lrange $lines $k [expr {$L - 1}]] {
            set ln [string trimright $ln]
            if {[string trim $ln] in {/* */}} {continue}
            lappend doc [regsub {^/\*} $ln ""]
        }
    } else {
        while {$k >= 0 && [string match //* [string trim [lindex $lines $k]]]} {incr k -1}
        set doc [lmap ln [lrange $lines $k+1 $L-1] {string trim $ln}]
    }
    if {[llength $doc] > 12} {set doc [list {*}[lrange $doc 0 11] …]}
    return $doc
}

# Texto antes de at para achar "x.Nome", inclusive em cadeias quebradas
# em linhas (o go exige o ponto no fim da linha):
#     return unsafe.ApplyOrErr0(f).
#         MaybeFailWith(...)
# Pega até 40 linhas antes (argumentos de várias linhas, como funções
# anônimas, ficam entre os parênteses) e junta o ponto ao nome seguinte.
proc qc::lang::go::exprBefore {at} {
    set s [$::qc::ed get "$at linestart - 40 lines" $at]
    return [regsub -all {\.[ \t]*\n\s*} $s .]
}

# hook defsAt: "pacote.Nome" no pacote importado; "x.Nome" nos campos e
# métodos (inclusive promovidos) do tipo de x, que pode ser uma cadeia
# (r.URL.Query); sem saber o tipo, os campos/métodos com esse nome no
# pacote atual e nos importados. Nome sem qualificação: as declarações do
# pacote atual, o próprio pacote importado ou a "builtin".
proc qc::lang::go::defsAt {name at} {
    set ed $::qc::ed
    set before [exprBefore $at]
    if {[string index $before end] eq "."} {
        set v [evalChain [chain [string range $before 0 end-1]] $at]
        if {[lindex $v 0] eq "pkg"} {
            return [lmap d [pkgDefs [lindex $v 1]] {
                if {[lindex $d 2] ne $name || [lindex $d 9] ni {func type var const}} {continue}
                set d
            }]
        }
        if {[lindex $v 0] eq "type"} {
            set r [lmap d [members [lrange $v 1 2]] {
                if {[lindex $d 2] ne $name} {continue}
                set d
            }]
            if {[llength $r]} {return $r}
        }
        # tipo desconhecido: candidatos pelo nome
        set r [memberCands $name]
        return [expr {[llength $r] ? $r : "-"}]
    }
    # nome de um pacote importado (fmt em fmt.Println)
    if {[$ed get "$at + [string length $name]c"] eq "."} {
        set dir [aliasDir $name]
        if {$dir ne ""} {
            set it [pkgItem $dir $name]
            if {$it ne ""} {return [list $it]}
        }
    }
    set r [lmap d [curDefs] {
        if {[lindex $d 2] ne $name || [lindex $d 9] ni {func type var const}} {continue}
        set d
    }]
    if {[llength $r]} {return $r}
    set wd [::qc::lget words go]
    foreach k {builtin type constant} {
        if {$name in [dict get $wd $k]} {return [builtinDefs $name]}
    }
    return -
}

# Campos e métodos chamados name no pacote atual e nos pacotes importados.
proc qc::lang::go::memberCands {name} {
    set dirs [list [curDir]]
    foreach {a p} [ctxImports ""] {
        set d [pkgDir $p]
        if {$d ne "" && $d ni $dirs} {lappend dirs $d}
    }
    set out {}
    foreach dir $dirs {
        foreach d [pkgDefs $dir] {
            if {[lindex $d 2] eq $name && [lindex $d 9] in {method field imethod}} {
                lappend out $d
            }
        }
    }
    return $out
}

# hook importFiles: os outros arquivos do pacote (mesmo sem pasta aberta).
proc qc::lang::go::importFiles {text file} {
    if {$file eq ""} {return {}}
    set tests [string match *_test.go $file]
    lmap f [glob -nocomplain -directory [file dirname $file] -types f *.go] {
        if {$f eq $file || (!$tests && [string match *_test.go $f])} {continue}
        set f
    }
}

# Primeira linha da assinatura, sem o corpo de funções de uma linha.
proc qc::lang::go::sigLine {d} {
    return [regsub {[ \t]*\{[^{}]*\}?[ \t]*$} [lindex [split [lindex $d 5] \n] 0] ""]
}

# Membros visíveis de ref: de outro pacote, só os exportados.
proc qc::lang::go::visibleMembers {ref} {
    set other [expr {[lindex $ref 0] ne [curDir]}]
    lmap d [members $ref] {
        if {$other && ![string is upper [string index [lindex $d 2] 0]]} {continue}
        set d
    }
}

# Tipo de um item de definição, se for a declaração de um tipo.
proc qc::lang::go::typeRefOf {d} {
    set kind [lindex $d 9]
    if {$kind eq "" && [regexp {^type[ \t]} [lindex $d 5]]} {set kind type}
    if {$kind ne "type"} {return ""}
    set f [lindex $d 0]
    return [list [expr {$f eq "" ? "" : [file dirname $f]}] [lindex $d 2]]
}

# hook tipExtra: métodos de um tipo (com os promovidos).
proc qc::lang::go::tipExtra {d} {
    set ref [typeRefOf $d]
    if {$ref eq ""} {return {}}
    set ms {}
    foreach x [visibleMembers $ref] {
        if {[lindex $x 9] ne "method"} {continue}
        set l [sigLine $x]
        if {[lindex $x 11] ne ""} {append l "   (de [lindex $x 11])"}
        lappend ms $l
    }
    if {![llength $ms]} {return {}}
    set out [list loc "métodos ([llength $ms]; Ctrl+F12 lista e navega):"]
    foreach m [lrange $ms 0 14] {lappend out sig $m}
    if {[llength $ms] > 15} {lappend out loc "+[expr {[llength $ms] - 15}] outros"}
    return $out
}

# hook typeMembers (Ctrl+F12): campos e métodos do tipo do nome no cursor
# (um tipo, ou uma variável/expressão cujo tipo dá para deduzir).
# Devolve {título {{rótulo item} ...}}.
proc qc::lang::go::typeMembers {name at} {
    set ed $::qc::ed
    set ref ""
    foreach d [defsAt $name $at] {
        if {$d eq "-"} {break}
        set ref [typeRefOf $d]
        if {$ref ne ""} {break}
    }
    if {$ref eq ""} {
        set end [$ed index "$at + [string length $name]c"]
        set call [expr {[$ed get $end] eq "("}]
        set segs [chain [$ed get "$at linestart" $end]]
        if {[llength $segs]} {
            if {$call} {lset segs end 1 1}
            set v [evalChain $segs $at]
            if {[lindex $v 0] eq "type"} {set ref [lrange $v 1 2]}
        }
    }
    if {$ref eq ""} {return {}}
    set items {}
    foreach kind {field imethod method} lbl {campo método método} {
        foreach x [lsort -index 2 [lmap x [visibleMembers $ref] {
                if {[lindex $x 9] ne $kind} {continue}; set x}]] {
            set l "$lbl   [string trim [sigLine $x]]"
            if {[lindex $x 11] ne ""} {append l "   (de [lindex $x 11])"}
            lappend items [list $l $x]
        }
    }
    lassign $ref dir tn
    set pkg [expr {$dir eq "" || $dir eq [curDir] ? "" : "[pkgName $dir]."}]
    return [list "$pkg$tn" $items]
}

# hook acMembers: depois de "pacote." os nomes exportados do pacote (se o
# pacote ainda não foi importado, o import entra ao aceitar); depois de
# "x." (ou "a.b().") os campos e métodos do tipo.
proc qc::lang::go::acMembers {before} {
    variable ID
    set at [$::qc::ed index "insert -[string length [::qc::acPrefix]]c"]
    set before [exprBefore $at]
    if {[string index $before end] ne "."} {return {}}
    set segs [chain [string range $before 0 end-1]]
    if {![llength $segs]} {return {}}
    set v [evalChain $segs $at]
    set add ""
    if {$v eq "" && [llength $segs] == 1 && ![lindex $segs 0 1]} {
        # pacote ainda não importado (biblioteca padrão, o próprio módulo ou
        # as dependências do go.mod): o import entra ao aceitar
        set q [lindex $segs 0 0]
        if {![localName $q]} {
            foreach p [importCands $q] {
                set d [pkgDir $p]
                if {$d ne ""} {
                    set v [list pkg $d]
                    set add $p
                    break
                }
            }
        }
    }
    set out {}
    switch -- [lindex $v 0] {
        pkg {
            foreach d [pkgDefs [lindex $v 1]] {
                set n [lindex $d 2]
                if {[lindex $d 9] in {func type var const} && [string is upper [string index $n 0]]} {
                    if {$add ne ""} {
                        lappend out [list $n $n [list ::qc::lang::go::addImport $add]]
                    } else {
                        lappend out $n
                    }
                }
            }
        }
        type {
            foreach d [visibleMembers [lrange $v 1 2]] {lappend out [lindex $d 2]}
        }
    }
    return [lsort -unique $out]
}

# hook unusedSkip: exportados (usados por outros pacotes), init e main.
proc qc::lang::go::unusedSkip {key} {
    return [expr {[string is upper [string index $key 0]] || $key in {init main}}]
}

# --- execução e verificação ----------------------------------------------------

proc qc::lang::go::jsonStr {s} {
    return "\"[string map {\\ \\\\ \" \\\" \n \\n \t \\t} $s]\""
}

# Arquivo de overlay do go (o arquivo real f com o conteúdo de tmp).
proc qc::lang::go::overlay {f tmp} {
    set ov [file join [file dirname $tmp] qconsole-overlay.json]
    ::qc::writeFile $ov "{\"Replace\": {[jsonStr [file normalize $f]]: [jsonStr $tmp]}}\n"
    return $ov
}

# O que passar ao go run/vet/test para o arquivo f: o pacote (".") quando
# há go.mod e outros arquivos do mesmo pacote sem main (num _test.go, mesmo
# com main); sem go.mod, a lista desses arquivos; senão só f.
proc qc::lang::go::targets {f} {
    set dir [file dirname $f]
    set code [$::qc::ed get 1.0 end-1c]
    if {![regexp -line {^package[ \t]+([[:alnum:]_]+)} $code -> pkg]} {return [list $f]}
    set sibs {}
    foreach s [lsort [glob -nocomplain -directory $dir -types f *.go]] {
        if {$s eq [file normalize $f] || $s eq $f || [string match *_test.go $s]} {continue}
        if {[catch {::qc::readFile $s} data]} {continue}
        if {![regexp -line {^package[ \t]+([[:alnum:]_]+)} $data -> p] || $p ne $pkg} {continue}
        if {[regexp -line {^//go:build.*\mignore\M} $data]} {continue}
        if {![string match *_test.go $f] && [regexp -line {^func[ \t]+main[ \t]*\(} $data]} {
            return [list $f]
        }
        lappend sibs $s $data
    }
    if {![llength $sibs] && ![string match *_test.go $f]} {return [list $f]}
    if {[::qc::findUp $dir go.mod] ne ""} {return [list .]}
    set out [list $f]
    foreach {s data} $sibs {
        if {![regexp -line {^//go:build} $data]} {lappend out $s}
    }
    return $out
}

# hook command: go run/vet no pacote real, com o texto do editor (overlay);
# _test.go roda com go test -v.
proc qc::lang::go::command {kind t cmd path wd} {
    set f $::qc::file
    if {$f eq "" || [string tolower [file extension $f]] ne ".go"} {return $cmd}
    switch -- $kind {
        tool {
            if {[dict get $t name] ne "vet"} {return $cmd}
            set i [lsearch -exact $cmd vet]
            set j [lsearch -exact $cmd $path]
            if {$i < 0 || $j < 0} {return $cmd}
            return [list {*}[lrange $cmd 0 $i] -overlay [overlay $f $path] \
                {*}[lrange $cmd $i+1 $j-1] {*}[targets $f] {*}[lrange $cmd $j+1 end]]
        }
        run {
            set i [lsearch -exact $cmd run]
            set j [lsearch -exact $cmd $path]
            if {$i < 0 || $j < 0} {return $cmd}
            set ov [overlay $f $path]
            set opts [lrange $cmd $i+1 $j-1]
            set pargs [lrange $cmd $j+1 end]
            if {[string match *_test.go $f]} {
                set c [list {*}[lrange $cmd 0 $i-1] test -overlay $ov -v {*}$opts {*}[targets $f]]
                if {[llength $pargs]} {lappend c -args {*}$pargs}
                return $c
            }
            return [list {*}[lrange $cmd 0 $i] -overlay $ov {*}$opts {*}[targets $f] {*}$pargs]
        }
    }
    return $cmd
}

# --- import automático ----------------------------------------------------------
# Catálogo nome do pacote -> caminhos de import: biblioteca padrão (GOROOT),
# pacotes do próprio módulo e das dependências do go.mod (require/replace).
# Usado ao aceitar um membro de pacote não importado ("strings.ToUpper"),
# ao completar o nome de um pacote e no Alt+Enter.

namespace eval qc::lang::go {
    variable CAT ;# CAT(std) / CAT(<go.mod>) = {chave dict nome -> caminhos}
    array set CAT {}
    variable catSkip {internal vendor testdata cmd example examples _examples}
}

# Pastas com pacotes (arquivos .go que não são _test) abaixo de base:
# lista de caminhos relativos ("" = a própria base). internal=1 aceita
# pastas internal (do próprio módulo).
proc qc::lang::go::pkgDirsUnder {base {internal 0} {max 3000}} {
    variable catSkip
    set out {}
    set todo [list ""]
    while {[llength $todo] && [llength $out] < $max} {
        set todo [lassign $todo rel]
        set d [expr {$rel eq "" ? $base : [file join $base $rel]}]
        foreach f [glob -nocomplain -directory $d -types f *.go] {
            if {![string match *_test.go $f]} {
                lappend out $rel
                break
            }
        }
        foreach sub [lsort [glob -nocomplain -directory $d -types d *]] {
            set t [file tail $sub]
            if {[string match {[._]*} $t] || $t in {vendor testdata}} {continue}
            if {$t in $catSkip && !($internal && $t eq "internal")} {continue}
            lappend todo [expr {$rel eq "" ? $t : "$rel/$t"}]
        }
    }
    return $out
}

proc qc::lang::go::catAdd {dv name path} {
    upvar 1 $dv d
    if {$name eq "" || $name eq "main"} {return}
    if {![dict exists $d $name] || $path ni [dict get $d $name]} {dict lappend d $name $path}
}

# dict nome -> caminhos da biblioteca padrão (uma vez).
proc qc::lang::go::stdCatalog {} {
    variable CAT
    set gr [dict get [env] GOROOT]
    if {[info exists CAT(std)] && [lindex $CAT(std) 0] eq $gr} {return [lindex $CAT(std) 1]}
    set d [dict create]
    if {$gr ne ""} {
        foreach rel [pkgDirsUnder [file join $gr src]] {
            if {$rel ne ""} {catAdd d [guessName $rel] $rel}
        }
    }
    set CAT(std) [list $gr $d]
    return $d
}

# dict nome -> caminhos do módulo do go.mod gm e das dependências dele.
proc qc::lang::go::modCatalog {gm} {
    variable CAT
    if {$gm eq "" || [catch {file mtime $gm} mt]} {return {}}
    if {[info exists CAT($gm)] && [lindex $CAT($gm) 0] == $mt} {return [lindex $CAT($gm) 1]}
    set d [dict create]
    set root [file dirname $gm]
    lassign [goMod $gm] mod reqs reps
    if {$mod ne ""} {
        foreach rel [pkgDirsUnder $root 1] {
            set dir [expr {$rel eq "" ? $root : [file join $root $rel]}]
            catAdd d [pkgName $dir] [expr {$rel eq "" ? $mod : "$mod/$rel"}]
        }
    }
    dict for {m v} $reqs {
        if {[dict exists $reps $m]} {
            lassign [dict get $reps $m] to tv
            if {[string match .* $to] || [file pathtype $to] eq "absolute"} {
                set dir [file join $root $to]
            } else {
                set dir [modDir $to $tv]
            }
        } else {
            set dir [modDir $m $v]
        }
        if {![file isdirectory $dir]} {continue}
        foreach rel [pkgDirsUnder $dir 0 1500] {
            set p [expr {$rel eq "" ? $m : "$m/$rel"}]
            catAdd d [guessName $p] $p
        }
    }
    set CAT($gm) [list $mt $d]
    return $d
}

proc qc::lang::go::curGoMod {} {
    if {![curSaved]} {return ""}
    return [::qc::findUp [file dirname $::qc::file] go.mod]
}

# Caminhos de import de um pacote chamado name que ainda não está
# importado: biblioteca padrão, o próprio módulo, dependências (os mais
# curtos primeiro em cada grupo).
proc qc::lang::go::importCands {name} {
    set out {}
    foreach src [list [stdCatalog] [modCatalog [curGoMod]]] {
        if {[dict exists $src $name]} {
            foreach p [lsort -command {apply {{a b} {
                    expr {[string length $a] - [string length $b]}}}} [dict get $src $name]] {
                if {$p ni $out} {lappend out $p}
            }
        }
    }
    set have [lmap {a p} [imports [$::qc::ed get 1.0 end-1c]] {set p}]
    return [lmap p $out {if {$p in $have} {continue}; set p}]
}

# O nome é uma variável/parâmetro/função do arquivo (então "x." não é pacote).
proc qc::lang::go::localName {q} {
    set N [::qc::reQuote $q]
    set text [$::qc::ed get 1.0 end-1c]
    foreach re [list "\\m$N\\s*(?:,\[^\\n=\]*)?:=" "\\m(?:var|const|func|type)\\s+$N\\M" \
            "\[(,\]\\s*$N\\s+\[\[:alpha:\]*\\\[\]" "\\mrange\\s+$N\\M" "\\m$N\\s*,\[^\\n\]*\\mrange\\M"] {
        if {[regexp -- $re $text]} {return 1}
    }
    return 0
}

proc qc::lang::go::isStd {path} {
    return [expr {[string first . [lindex [split $path /] 0]] < 0}]
}

# Acrescenta import "path" ao editor, como o goimports: no bloco import (...)
# em ordem, a biblioteca padrão separada das outras por uma linha em branco.
proc qc::lang::go::addImport {path} {
    set ed $::qc::ed
    set text [$ed get 1.0 end-1c]
    foreach {a p} [imports $text] {
        if {$p eq $path} {return}
    }
    set lines [split $text \n]
    set spec "\"$path\""
    set std [isStd $path]
    set blk 0
    set end 0
    set single {}
    set pkgLine 0
    set i 0
    foreach l $lines {
        incr i
        if {!$pkgLine && [regexp {^package[ \t]} $l]} {set pkgLine $i}
        if {!$blk && [regexp {^import[ \t]*\([ \t]*$} $l]} {
            set blk $i
        } elseif {$blk && !$end && [regexp {^[ \t]*\)} $l]} {
            set end $i
        } elseif {[regexp {^import[ \t]+((?:[[:alnum:]_.]+[ \t]+)?"[^"]+")} $l -> sp]} {
            lappend single $i $sp
        }
    }
    if {$blk && $end} {
        # linhas do bloco: posição pela ordem, dentro do grupo certo
        set at ""
        set lastSame 0
        set lastStd 0
        set firstOther 0
        for {set k [expr {$blk + 1}]} {$k < $end} {incr k} {
            if {![regexp {"([^"]+)"} [lindex $lines $k-1] -> p]} {continue}
            if {[isStd $p]} {set lastStd $k} elseif {!$firstOther} {set firstOther $k}
            if {[isStd $p] != $std} {continue}
            set lastSame $k
            if {$at eq "" && [string compare $p $path] > 0} {set at $k}
        }
        if {$at ne ""} {
            $ed insert $at.0 "\t$spec\n"
        } elseif {$lastSame} {
            $ed insert [expr {$lastSame + 1}].0 "\t$spec\n"
        } elseif {$std} {
            # primeiro da biblioteca padrão: no começo do bloco
            $ed insert [expr {$blk + 1}].0 [expr {$firstOther ? "\t$spec\n\n" : "\t$spec\n"}]
        } else {
            $ed insert $end.0 [expr {$lastStd ? "\n\t$spec\n" : "\t$spec\n"}]
        }
    } elseif {[llength $single]} {
        # import "x" -> bloco com os dois (ou mais)
        set specs [list $spec]
        foreach {ln sp} $single {lappend specs $sp}
        set stdS {}
        set other {}
        foreach sp $specs {
            regexp {"([^"]+)"} $sp -> p
            if {[isStd $p]} {lappend stdS [list $p $sp]} else {lappend other [list $p $sp]}
        }
        set body ""
        foreach x [lsort -index 0 $stdS] {append body "\t[lindex $x 1]\n"}
        if {[llength $stdS] && [llength $other]} {append body \n}
        foreach x [lsort -index 0 $other] {append body "\t[lindex $x 1]\n"}
        set first [lindex $single 0]
        set last [lindex $single end-1]
        $ed delete $first.0 [expr {$last + 1}].0
        $ed insert $first.0 "import (\n$body)\n"
    } elseif {$pkgLine} {
        $ed insert "$pkgLine.0 lineend" "\n\nimport $spec"
    } else {
        $ed insert 1.0 "import $spec\n\n"
    }
    set ::qc::status "import $spec"
}

# hook acMore: nomes de pacotes ainda não importados ("json  (encoding/json)").
proc qc::lang::go::acMore {prefix} {
    if {[string length $prefix] < 2 || ![string is lower [string index $prefix 0]]} {return {}}
    set out {}
    set have [lmap {a p} [imports [$::qc::ed get 1.0 end-1c]] {set p}]
    foreach src [list [stdCatalog] [modCatalog [curGoMod]]] {
        dict for {name paths} [dict filter $src key $prefix*] {
            foreach p $paths {
                if {$p in $have} {continue}
                lappend out [list "$name  ($p)" $name [list ::qc::lang::go::addImport $p]]
                if {[llength $out] >= 200} {return $out}
            }
        }
    }
    return $out
}

# Alt+Enter: importa o pacote com o nome no cursor (com vários, um menu).
proc qc::lang::go::importName {word at} {
    foreach {a p} [imports [$::qc::ed get 1.0 end-1c]] {
        if {$a eq $word || ($a eq "" && [guessName $p] eq $word)} {
            set ::qc::status "$word já está importado ($p)"
            return
        }
    }
    set cands [importCands $word]
    if {![llength $cands]} {
        set ::qc::status "Pacote $word não encontrado (biblioteca padrão, módulo e go.mod)"
        return
    }
    if {[llength $cands] == 1} {
        ::qc::atomic [list ::qc::lang::go::addImport [lindex $cands 0]]
        return
    }
    set ed $::qc::ed
    set m .imppop
    destroy $m
    menu $m -tearoff 0
    foreach p $cands {
        $m add command -label $p -command [list ::qc::atomic [list ::qc::lang::go::addImport $p]]
    }
    set bb [$ed bbox $at]
    if {![llength $bb]} {set bb {0 0 0 0}}
    tk_popup $m [expr {[winfo rootx $ed] + [lindex $bb 0]}] \
        [expr {[winfo rooty $ed] + [lindex $bb 1] + [lindex $bb 3]}]
}
