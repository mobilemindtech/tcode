# C -- destaque, compilar e executar (gcc/clang), verificação (o próprio
# compilador com -fsyntax-only -Wall -Wextra), formatação (clang-format;
# sem ele, reindentação embutida), F12/dica que entram nos headers
# (#include "..." e <...>, nos diretórios do compilador), membros de
# struct/union no autocompletar (depois de "." e "->") e Ctrl+F12.
#
# Sem servidor de linguagem: as declarações são lidas dos fontes (cache por
# arquivo/mtime). O tipo de uma variável vem da declaração mais próxima
# antes do cursor (local, parâmetro ou global); cadeias como a.b->c[i].d e
# f()->x são seguidas pelos tipos dos campos e pelo retorno das funções,
# passando por typedefs.

# tclint-disable line-length
qc::language c {
    name       C
    closeFormat c
    ext        {.c .h}
    comment    //
    commentRe  {[ \t]//[^"]*$}
    indent     4
    indentAfter {(?:[\{\(]|^[ \t]*(?:case\M[^\n]*|default[ \t]*):|^[ \t]*(?:(?:else[ \t]+)?if|for|while)[ \t]*\(.*\)|^[ \t]*(?:else|do))[ \t]*$}
    dedentChars "\}\)\]"
    autoPairs  {() [] \{\} \"\" ''}
    rainbow    1
    tokens {
        directive {^[ \t]*#[ \t]*include[ \t]*(?:<[^>\n]*>)?}
        directive {^[ \t]*#[ \t]*[A-Za-z_]+}
        comment   {//[^\n]*}
        comment   {/\*(?:[^*]|\*(?!/))*(?:\*/)?}
        string    {(?:\m(?:u8|u|U|L))?"(?:[^"\\\n]|\\.)*"?}
        string    {(?:\m(?:u8|u|U|L))?'(?:[^'\\\n]|\\.)+'}
        number    {\m(?:0[xX][0-9a-fA-F']+(?:\.[0-9a-fA-F']*)?(?:[pP][-+]?[0-9]+)?|0[bB][01']+|[0-9][0-9']*(?:\.[0-9']*)?(?:[eE][-+]?[0-9]+)?)(?:[uU]?[lL]{0,2}|[lL]{0,2}[uU]?|[fFlL]|wb|WB|uwb|UWB)?\M|\.[0-9]+(?:[eE][-+]?[0-9]+)?[fFlL]?\M}
        word      {[A-Za-z_][A-Za-z0-9_]*}
        brace     {[][(){}]}
    }
    words {
        keyword {
            auto break case const continue default do else enum extern for goto
            if inline register restrict return sizeof static struct switch
            typedef union volatile while _Alignas _Alignof _Atomic _Generic
            _Noreturn _Static_assert _Thread_local alignas alignof constexpr
            static_assert thread_local typeof typeof_unqual asm __asm__
            __attribute__ __restrict __inline __extension__
        }
        type {
            void char short int long float double signed unsigned _Bool bool
            _Complex _Imaginary _BitInt size_t ssize_t ptrdiff_t intptr_t
            uintptr_t intmax_t uintmax_t int8_t int16_t int32_t int64_t
            uint8_t uint16_t uint32_t uint64_t off_t time_t clock_t wchar_t
            char8_t char16_t char32_t FILE va_list pid_t nullptr_t
        }
        constant {
            NULL true false nullptr EOF stdin stdout stderr EXIT_SUCCESS
            EXIT_FAILURE errno __FILE__ __LINE__ __func__ __DATE__ __TIME__
        }
        builtin {
            printf fprintf sprintf snprintf vprintf vfprintf scanf fscanf sscanf
            puts fputs putchar fputc getchar fgetc fgets fopen fclose fread
            fwrite fseek ftell rewind fflush perror malloc calloc realloc free
            exit abort atexit atoi atol atof strtol strtoul strtod qsort bsearch
            abs labs rand srand getenv system memcpy memmove memset memcmp
            strlen strcpy strncpy strcat strncat strcmp strncmp strchr strrchr
            strstr strtok strdup strerror assert isalpha isdigit isalnum isspace
            isupper islower toupper tolower sqrt pow sin cos tan exp log floor
            ceil fabs time clock
        }
    }
    sub { string {{^(?:u8|u|U|L)?"} interp {%[-+ #0']*(?:[0-9]+|\*)?(?:\.(?:[0-9]+|\*))?(?:hh|h|ll|l|j|z|t|L)?[diouxXeEfFgGaAcspn%]|\\(?:[abfnrtv\\'"?]|x[0-9a-fA-F]+|u[0-9a-fA-F]{4}|U[0-9a-fA-F]{8}|[0-7]{1,3})}} }
    defPatterns {{^[ \t]*#[ \t]*define[ \t]+([A-Za-z_][A-Za-z0-9_]*)}}
    runners {
        {name gcc label gcc exe {gcc cc} args {%O %F %A} version {--version}
         versionRe {\) ([0-9]+\.[0-9]+[.0-9]*)} optsHint "-std=c23   -O2   -fsanitize=address   -lpthread"}
        {name clang label clang exe {clang} args {%O %F %A} version {--version}
         versionRe {version ([0-9]+\.[0-9]+[.0-9]*)} optsHint "-std=c23   -O2   -fsanitize=address   -lpthread"}
    }
    errPatterns {{%F:([0-9]+):([0-9]+):} {%F:([0-9]+):}}
    warnRe   {: warning:}
    infoRe   {: note:|: In function|^In file included from|^[ \t]+from |^[ \t]*[0-9]* \|}
    linters {
        {name cc label "compilador (-fsyntax-only -Wall -Wextra)" useRunner 1 exe {gcc}
         args {-fsyntax-only -Wall -Wextra -I%R %O %F}
         errPatterns {{%F:([0-9]+):([0-9]+):}} warnRe {: warning:} errRe {: error:}
         infoRe {: note:|: In function|^In file included from|^[ \t]+from |^[ \t]*[0-9]* \|}}
    }
    formatters {
        {name clang-format label clang-format exe {clang-format} args {--assume-filename=%N %F}
         output stdout}
    }
}
# tclint-enable line-length

qc::template c "Programa" {#include <stdio.h>
#include <stdlib.h>

int main(int argc, char *argv[])
{
    printf("Olá, C (@VERSION@)\n");
    return EXIT_SUCCESS;
}
}

qc::template c "Lista ligada" {#include <stdio.h>
#include <stdlib.h>

typedef struct node {
    int value;
    struct node *next;
} Node;

static Node *push(Node *head, int value)
{
    Node *n = malloc(sizeof *n);
    if (!n) {
        perror("malloc");
        exit(EXIT_FAILURE);
    }
    n->value = value;
    n->next = head;
    return n;
}

int main(void)
{
    Node *list = NULL;
    for (int i = 1; i <= 5; i++)
        list = push(list, i * i);
    for (Node *p = list; p; p = p->next)
        printf("%d ", p->value);
    printf("\n");
    while (list) {
        Node *next = list->next;
        free(list);
        list = next;
    }
    return 0;
}
}

namespace eval qc::lang::c {
    variable PD ;# PD(<arquivo>) = {mtime informações}
    array set PD {}
    variable DI ;# DI(<arquivo>) = {mtime includes {"x"|<x> ...}}
    array set DI {}
    variable QUAL {const volatile static extern register inline restrict __restrict
        __restrict__ _Atomic __inline __inline__ __extension__ auto constexpr
        thread_local _Thread_local _Noreturn noreturn}
}

# --- leitura das declarações --------------------------------------------------

# Texto com comentários, strings, caracteres e linhas de pré-processador
# trocados por espaços (as posições e as quebras de linha continuam).
proc qc::lang::c::clean {text} {
    set re {(?w)//[^\n]*|/\*(?:[^*]|\*(?!/))*(?:\*/|$)|"(?:[^"\\\n]|\\.)*"|'(?:[^'\\\n]|\\.)*'|^[ \t]*#(?:[^\n]*\\\n)*[^\n]*}
    set out ""
    set pos 0
    foreach m [regexp -all -inline -indices -- $re $text] {
        lassign $m a z
        if {$z < $a} {continue}
        append out [string range $text $pos $a-1]
        append out [regsub -all {[^\n]} [string range $text $a $z] " "]
        set pos [expr {$z + 1}]
    }
    append out [string range $text $pos end]
    return $out
}

# Tipo normalizado: sem qualificadores, ponteiros e espaços extras
# ("const struct node *" -> "struct node").
proc qc::lang::c::normType {ts} {
    variable QUAL
    set ws {}
    foreach w [regexp -all -inline {[A-Za-z_@][A-Za-z0-9_@]*} $ts] {
        if {$w ni $QUAL} {lappend ws $w}
    }
    return [join $ws " "]
}

# Declaradores de uma declaração s (posição base no texto): lista
# {nome posição tipo}. "int *a, b[3], (*f)(int)" -> a, b, f com tipo int.
proc qc::lang::c::decls {s base {type ""}} {
    set out {}
    # vírgulas fora de parênteses/colchetes
    set parts {}
    set depth 0
    set st 0
    set n [string length $s]
    for {set i 0} {$i < $n} {incr i} {
        switch -- [string index $s $i] {
            ( - \[ - \{ {incr depth}
            ) - \] - \} {incr depth -1}
            , {
                if {$depth == 0} {
                    lappend parts $st [expr {$i - 1}]
                    set st [expr {$i + 1}]
                }
            }
        }
    }
    lappend parts $st [expr {$n - 1}]
    set first 1
    foreach {a z} $parts {
        set ch [string range $s $a $z]
        # ponteiro para função: (*nome)(...)
        if {[regexp -indices {\(\s*\*+\s*(?:const\s+)?([A-Za-z_]\w*)\s*\)} $ch -> nm]} {
            if {$first} {set type [normType [string range $ch 0 [lindex $nm 0]-1]]}
            lappend out [string range $ch {*}$nm] [expr {$base + $a + [lindex $nm 0]}] ""
            set first 0
            continue
        }
        # sem inicializador e sem largura de campo de bits
        set cut [string length $ch]
        set d 0
        for {set i 0} {$i < [string length $ch]} {incr i} {
            set x [string index $ch $i]
            if {$x in {( [}} {incr d}
            if {$x in {) ]}} {incr d -1}
            if {$d == 0 && $x in {= :}} {set cut $i; break}
        }
        set dc [string range $ch 0 $cut-1]
        if {![regexp -indices {([A-Za-z_]\w*)\s*(?:\[[^\]]*\]\s*)*$} $dc -> nm]} {
            set first 0
            continue
        }
        if {$first} {
            set pre [string range $dc 0 [lindex $nm 0]-1]
            # sem tipo antes do nome: só vale se o tipo veio de fora
            if {[string trim [string map {* ""} $pre]] ne ""} {
                set type [normType $pre]
            } elseif {$type eq ""} {
                return {}
            }
            set first 0
        }
        lappend out [string range $dc {*}$nm] [expr {$base + $a + [lindex $nm 0]}] $type
    }
    return $out
}

# Membros do corpo de struct/union/enum (c[open] = "{", c[close] = "}").
# Lista {nome posição tipo dono tipoDoCampo}; structs aninhados com nome
# também entram como tag.
proc qc::lang::c::aggBody {c open close kw owner} {
    set out {}
    if {$kw eq "enum"} {
        set body [string range $c $open+1 $close-1]
        set base [expr {$open + 1}]
        foreach {m g} [regexp -all -inline -indices {(?:^|,)\s*([A-Za-z_]\w*)} $body] {
            lappend out [string range $body {*}$g] [expr {$base + [lindex $g 0]}] enumconst $owner ""
        }
        return $out
    }
    set i [expr {$open + 1}]
    set st $i
    while {$i < $close} {
        set ch [string index $c $i]
        if {$ch eq "\{"} {
            # struct/union aninhado
            set depth 1
            set j $i
            while {$depth > 0 && [incr j] < $close} {
                switch -- [string index $c $j] {
                    "\{" {incr depth}
                    "\}" {incr depth -1}
                }
            }
            set head [string range $c $st $i-1]
            set e [string first ";" $c $j]
            if {$e < 0 || $e > $close} {set e $close}
            set tail [string range $c $j+1 $e-1]
            set nkw struct
            set tag ""
            regexp {\m(struct|union|enum)\M\s*([A-Za-z_]\w*)?\s*$} $head -> nkw tag
            set hasDecl [regexp {[A-Za-z_]} $tail]
            if {$tag ne ""} {
                set nown "$nkw $tag"
                regexp -indices {([A-Za-z_]\w*)\s*$} $head -> tg
                lappend out $tag [expr {$st + [lindex $tg 0]}] tag "" $nown
            } elseif {$hasDecl} {
                set nown "@$i"
            } else {
                set nown $owner ;# anônimo: os membros são do struct de fora
            }
            lappend out {*}[aggBody $c $i $j $nkw $nown]
            foreach {n p t} [decls $tail [expr {$j + 1}] $nown] {
                lappend out $n $p field $owner $nown
            }
            set i [expr {$e + 1}]
            set st $i
            continue
        }
        if {$ch eq ";"} {
            foreach {n p t} [decls [string range $c $st $i-1] $st] {
                lappend out $n $p field $owner $t
            }
            set st [expr {$i + 1}]
        }
        incr i
    }
    return $out
}

# Declarações do texto: lista {nome posição tipo dono tipoTexto}. tipo:
# func proto macro tag typedef field enumconst var. dono: tipo dos campos
# ("struct node", nome do typedef de um struct anônimo, "@pos"); tipoTexto:
# tipo do campo/variável, retorno da função, o que o typedef nomeia.
proc qc::lang::c::scan {text} {
    variable scanText
    variable scanRes
    if {[info exists scanText] && $scanText eq $text} {return $scanRes}
    set c [clean $text]
    set out {}
    foreach {m g} [regexp -all -inline -indices -line {^[ \t]*#[ \t]*define[ \t]+([A-Za-z_]\w*)} $text] {
        lappend out [string range $text {*}$g] [lindex $g 0] macro "" ""
    }
    set depth 0
    set par 0
    set st 0
    set ext 0
    set hs 0
    set bo 0
    set agg ""
    foreach e [regexp -all -inline -indices {[{};()]} $c] {
        set p [lindex $e 0]
        switch -- [string index $c $p] {
            ( {incr par}
            ) {if {$par > 0} {incr par -1}}
            "\{" {
                if {$depth == 0 && $par == 0} {
                    set head [string range $c $st $p-1]
                    # extern "C" { ... }: transparente
                    if {[regexp {^\s*extern\s*$} $head]} {
                        incr ext
                        set st [expr {$p + 1}]
                        continue
                    }
                    set hs $st
                    set bo $p
                }
                incr depth
            }
            "\}" {
                if {$depth == 0} {
                    if {$ext > 0} {incr ext -1}
                    set st [expr {$p + 1}]
                    continue
                }
                incr depth -1
                if {$depth == 0 && $par == 0} {
                    set head [string range $c $hs $bo-1]
                    if {[regexp {\m(struct|union|enum)\M[^()=]*$} $head]} {
                        set agg [list $hs $bo $p]
                    } else {
                        lappend out {*}[funcDef $c $hs $bo func]
                        set st [expr {$p + 1}]
                    }
                }
            }
            ; {
                if {$depth == 0 && $par == 0} {
                    if {$agg ne ""} {
                        lappend out {*}[aggDef $c {*}$agg $p]
                        set agg ""
                    } else {
                        lappend out {*}[stmt $c $st $p]
                    }
                    set st [expr {$p + 1}]
                }
            }
        }
    }
    set scanText $text
    set scanRes $out
    return $out
}

# Cabeçalho de função (definição ou protótipo) entre a e b.
proc qc::lang::c::funcDef {c a b kind} {
    set head [string range $c $a $b-1]
    foreach {m g} [regexp -all -inline -indices {([A-Za-z_]\w*)\s*\(} $head] {
        set n [string range $head {*}$g]
        if {$n in {__attribute__ __declspec __asm__ asm __typeof__ typeof alignas _Alignas}} {continue}
        set pre [string range $head 0 [lindex $g 0]-1]
        # (*f)(...): ponteiro, não função
        if {[regexp {\(\s*\*\s*$} $pre]} {return {}}
        if {[string trim $pre] eq "" || [string first = $pre] >= 0} {return {}}
        if {[string match __* $n] || [regexp {\mtypedef\M} $pre]} {return {}}
        if {$n in {if while for switch return sizeof}} {return {}}
        regsub -all {\m__attribute__\s*\(\(.*?\)\)} $pre "" pre
        return [list $n [expr {$a + [lindex $g 0]}] $kind "" [normType $pre]]
    }
    return {}
}

# Declaração de topo terminada em ";" entre a e b (sem corpo).
proc qc::lang::c::stmt {c a b} {
    set s [string range $c $a $b-1]
    if {[regexp -indices {\mtypedef\M} $s t]} {
        set rest [string range $s [lindex $t 1]+1 end]
        set base [expr {$a + [lindex $t 1] + 1}]
        set out {}
        foreach {n p ty} [decls $rest $base] {
            # typedef de ponteiro para função: o tipo não tem membros
            lappend out $n $p typedef "" $ty
        }
        return $out
    }
    # protótipo: nome( antes de qualquer "="
    set k [string first ( $s]
    set eq [string first = $s]
    if {$k >= 0 && ($eq < 0 || $k < $eq) && ![regexp {\(\s*\*} [string range $s $k end]]} {
        return [funcDef $c $a [expr {$a + [string length $s]}] proto]
    }
    set out {}
    foreach {n p ty} [decls $s $a] {
        if {[string match __* $n]} {continue}
        lappend out $n $p var "" $ty
    }
    return $out
}

# struct/union/enum de topo: tag, membros e o que vem depois do "}".
proc qc::lang::c::aggDef {c hs bo bc e} {
    set head [string range $c $hs $bo-1]
    set kw struct
    set tag ""
    regexp {\m(struct|union|enum)\M\s*([A-Za-z_]\w*)?\s*$} $head -> kw tag
    set td [regexp {\mtypedef\M} $head]
    set tail [string range $c $bc+1 $e-1]
    set names [decls $tail [expr {$bc + 1}] x]
    set out {}
    if {$tag ne ""} {
        set owner "$kw $tag"
        regexp -indices {([A-Za-z_]\w*)\s*$} $head -> tg
        lappend out $tag [expr {$hs + [lindex $tg 0]}] tag "" $owner
    } elseif {$td && [llength $names]} {
        set owner [lindex $names 0]
    } else {
        set owner "@$bo"
    }
    foreach {n p -} $names {
        if {$td} {
            lappend out $n $p typedef "" [expr {$owner eq $n ? "" : $owner}]
        } else {
            lappend out $n $p var "" $owner
        }
    }
    lappend out {*}[aggBody $c $bo $bc $kw $owner]
    return $out
}

# hook defsExtra: tudo menos as macros (essas vêm de defPatterns).
proc qc::lang::c::defsExtra {text} {
    set out {}
    foreach {n pos kd own ty} [scan $text] {
        if {$kd ne "macro"} {lappend out $n $pos}
    }
    return $out
}

# Definições no formato de qc::findDefs + tipo, dono e tipoTexto.
proc qc::lang::c::textItems {text f w} {
    set kinds [dict create]
    foreach {n pos kd own ty} [scan $text] {
        if {![dict exists $kinds $pos]} {dict set kinds $pos [list $kd $own $ty]}
    }
    set starts {0}
    foreach r [regexp -all -inline -indices \n $text] {
        lappend starts [expr {[lindex $r 0] + 1}]
    }
    set out {}
    foreach d [::qc::defsIn $text c] {
        set pos [expr {[lindex $starts [lindex $d 1]-1] + [lindex $d 2]}]
        set ko [expr {[dict exists $kinds $pos] ? [dict get $kinds $pos] : {macro {} {}}}]
        lappend out [list $f $w {*}$d {*}$ko]
    }
    return $out
}

# Definições de um arquivo (aba aberta: texto do editor; senão cache por
# mtime). f "" = editor ativo não salvo.
proc qc::lang::c::fileItems {f} {
    variable PD
    variable LIVE
    set w [expr {$f eq "" ? $::qc::ed : [::qc::tabForFile $f]}]
    if {$w ne ""} {
        set text [$w get 1.0 end-1c]
        if {![info exists LIVE($w)] || [lindex $LIVE($w) 0] ne $text} {
            set LIVE($w) [list $text [textItems $text $f $w]]
        }
        return [lindex $LIVE($w) 1]
    }
    if {[catch {file mtime $f} mt]} {return {}}
    if {![info exists PD($f)] || [lindex $PD($f) 0] != $mt} {
        if {[catch {::qc::readFile $f} data]} {return {}}
        set PD($f) [list $mt [textItems $data $f ""]]
    }
    return [lindex $PD($f) 1]
}

# --- headers ------------------------------------------------------------------

# Diretórios de include do compilador (cc -xc -E -v), uma vez.
proc qc::lang::c::sysDirs {} {
    variable SYS
    if {[info exists SYS]} {return $SYS}
    set SYS {}
    set rn [::qc::currentRunner c]
    set exe [expr {$rn eq "" ? "" : [::qc::findExe $rn c]}]
    if {$exe ne "" && ![catch {exec {*}$exe -xc -E -v - < /dev/null 2>@1} out]} {
        set on 0
        foreach l [split $out \n] {
            if {[string match "#include <...>*" $l]} {set on 1; continue}
            if {[string match "End of search list*" $l]} {break}
            if {$on && [file isdirectory [string trim $l]]} {
                lappend SYS [file normalize [string trim $l]]
            }
        }
    }
    foreach d {/usr/local/include /usr/include} {
        if {[file isdirectory $d] && $d ni $SYS} {lappend SYS $d}
    }
    return $SYS
}

# Includes diretos de um texto: lista {"nome"|<nome> ...}.
proc qc::lang::c::includes {text} {
    set out {}
    foreach {m q n} [regexp -all -inline -line {^[ \t]*#[ \t]*include[ \t]*([<"])([^>"]+)[>"]} $text] {
        lappend out $q$n
    }
    return $out
}

# Arquivo de um include visto do arquivo from ("" se não achar).
proc qc::lang::c::resolveInc {inc from} {
    set q [string index $inc 0]
    set n [string range $inc 1 end]
    set dirs {}
    if {$q eq "\""} {
        if {$from ne ""} {lappend dirs [file dirname $from]}
        set root $::qc::cfg(folder)
        if {$root ne ""} {lappend dirs $root [file join $root include] [file join $root src]}
    }
    lappend dirs {*}[sysDirs]
    foreach d $dirs {
        set p [file join $d $n]
        if {[file isfile $p]} {return [file normalize $p]}
    }
    return ""
}

proc qc::lang::c::fileIncludes {f} {
    variable DI
    if {[catch {file mtime $f} mt]} {return {}}
    if {[info exists DI($f)] && [lindex $DI($f) 0] == $mt} {return [lindex $DI($f) 1]}
    set incs {}
    if {![catch {::qc::readFile $f} data]} {set incs [includes $data]}
    set DI($f) [list $mt $incs]
    return $incs
}

# Headers incluídos pelo editor ativo (transitivos, até 150) e os outros
# .c/.h da pasta do arquivo.
proc qc::lang::c::knownFiles {} {
    set cur $::qc::file
    set out {}
    set seen [dict create]
    if {$cur ne ""} {dict set seen [file normalize $cur] 1}
    set queue {}
    foreach inc [includes [$::qc::ed get 1.0 end-1c]] {lappend queue $inc $cur}
    while {[llength $queue] && [llength $out] < 150} {
        set queue [lassign $queue inc from]
        set f [resolveInc $inc $from]
        if {$f eq "" || [dict exists $seen $f]} {continue}
        dict set seen $f 1
        lappend out $f
        foreach i2 [fileIncludes $f] {lappend queue $i2 $f}
    }
    if {$cur ne ""} {
        set n 0
        foreach f [lsort [glob -nocomplain -directory [file dirname $cur] -types f *.c *.h]] {
            set f [file normalize $f]
            if {[dict exists $seen $f] || [incr n] > 60} {continue}
            lappend out $f
        }
    }
    return $out
}

# hook importFiles: os headers e os fontes vizinhos (para F12/dica).
proc qc::lang::c::importFiles {text file} {
    return [knownFiles]
}

# Índice das definições conhecidas (editor + knownFiles): dict com
# typedefs (nome -> tipoTexto), fields (dono -> itens), funcs (nome ->
# itens), vars (nome -> itens), tags (nome completo -> itens).
proc qc::lang::c::index {} {
    set typedefs [dict create]
    set fields [dict create]
    set funcs [dict create]
    set vars [dict create]
    set tags [dict create]
    foreach f [list "" {*}[knownFiles]] {
        if {$f eq "" && $::qc::file ne "" && [::qc::tabForFile $::qc::file] ne ""} {
            set items [fileItems $::qc::file]
        } else {
            set items [fileItems $f]
        }
        foreach d $items {
            lassign [lrange $d 9 11] kd own ty
            set n [lindex $d 2]
            switch -- $kd {
                typedef {if {![dict exists $typedefs $n]} {dict set typedefs $n $ty}}
                field - enumconst {dict lappend fields $own $d}
                func - proto {dict lappend funcs $n $d}
                var {dict lappend vars $n $d}
                tag {dict lappend tags $ty $d}
            }
        }
    }
    return [dict create typedefs $typedefs fields $fields funcs $funcs vars $vars tags $tags]
}

# --- tipos --------------------------------------------------------------------

# Tipo (texto) -> chave dos membros ("struct node", nome de typedef de struct
# anônimo, "@pos"), seguindo typedefs; "" se não for struct/union/enum.
proc qc::lang::c::typeKey {ts ix} {
    set n [normType $ts]
    for {set k 0} {$k < 8} {incr k} {
        if {[regexp {^(?:struct|union|enum) [A-Za-z_]\w*$} $n] || [string match @* $n]} {return $n}
        if {![dict exists $ix typedefs $n]} {
            return [expr {[dict exists $ix fields $n] ? $n : ""}]
        }
        set u [dict get $ix typedefs $n]
        if {$u eq ""} {return $n}
        set n [normType $u]
    }
    return ""
}

# Expressão antes da posição: "a.b->c[i].f()" -> {{a 0} {b 0} {c 0} {f 1}}.
proc qc::lang::c::chain {s} {
    set s [string trimright $s]
    set segs {}
    set i [expr {[string length $s] - 1}]
    while {$i >= 0} {
        set call 0
        # índices e chamadas depois do nome
        while {$i >= 0 && [string index $s $i] in {) ]}} {
            set cl [string index $s $i]
            set op [expr {$cl eq ")" ? "(" : "\["}]
            if {$cl eq ")"} {set call 1}
            set depth 0
            while {$i >= 0} {
                set ch [string index $s $i]
                if {$ch eq $cl} {incr depth}
                if {$ch eq $op} {incr depth -1}
                incr i -1
                if {$depth == 0} {break}
            }
            if {$depth != 0} {return {}}
            while {$i >= 0 && [string index $s $i] in {" " "\t"}} {incr i -1}
        }
        if {![regexp {([A-Za-z_]\w*)$} [string range $s 0 $i] -> name]} {return {}}
        set segs [linsert $segs 0 [list $name $call]]
        incr i -[string length $name]
        while {$i >= 0 && [string index $s $i] in {" " "\t"}} {incr i -1}
        if {$i >= 0 && [string index $s $i] eq "."} {
            incr i -1
        } elseif {$i >= 1 && [string range $s $i-1 $i] eq "->"} {
            incr i -2
        } else {
            break
        }
        while {$i >= 0 && [string index $s $i] in {" " "\t"}} {incr i -1}
    }
    return $segs
}

# Tipo (texto) da variável q no ponto at: a declaração mais próxima antes
# (local ou parâmetro) ou a global.
proc qc::lang::c::varType {q at ix} {
    if {![regexp {^[A-Za-z_]\w*$} $q]} {return ""}
    set before [clean [$::qc::ed get "$at - 400 lines linestart" $at]]
    set re [string map [list @Q $q] {(?:\m(struct|union|enum)\s+)?\m([A-Za-z_]\w*)[\s*]+(?:(?:const|restrict|volatile)\s+)?\m@Q\M\s*(?:\[[^\]]*\]\s*)*[=;,)\[]}]
    set best ""
    foreach {m kw t} [regexp -all -inline -- $re $before] {
        if {$t in {return else case goto sizeof typedef do}} {continue}
        set best [expr {$kw ne "" ? "$kw $t" : $t}]
    }
    if {$best ne ""} {return $best}
    if {[dict exists $ix vars $q]} {return [lindex [dict get $ix vars $q] 0 11]}
    return ""
}

# Chave do tipo da expressão (lista de chain), ou "".
proc qc::lang::c::evalChain {segs at ix} {
    if {![llength $segs]} {return ""}
    lassign [lindex $segs 0] head call
    if {$call} {
        if {![dict exists $ix funcs $head]} {return ""}
        set ts [lindex [dict get $ix funcs $head] 0 11]
    } else {
        set ts [varType $head $at $ix]
    }
    set key [typeKey $ts $ix]
    foreach seg [lrange $segs 1 end] {
        if {$key eq "" || ![dict exists $ix fields $key]} {return ""}
        set name [lindex $seg 0]
        set next ""
        foreach d [dict get $ix fields $key] {
            if {[lindex $d 2] eq $name} {
                set next [typeKey [lindex $d 11] $ix]
                break
            }
        }
        set key $next
    }
    return $key
}

# Membros (itens) da chave de tipo.
proc qc::lang::c::membersOf {key ix} {
    if {$key eq "" || ![dict exists $ix fields $key]} {return {}}
    return [dict get $ix fields $key]
}

# Texto antes de at sem o "." / "->" do fim, ou "" se não for acesso a membro.
proc qc::lang::c::memberBase {before} {
    if {[string index $before end] eq "."} {return [list 1 [string range $before 0 end-1]]}
    if {[string range $before end-1 end] eq "->"} {return [list 1 [string range $before 0 end-2]]}
    return {0 ""}
}

# --- hooks do editor ----------------------------------------------------------

# Destaque: nome da função na definição (linha começando na coluna 0) e
# tag depois de struct/union/enum; nomes terminados em _t como tipo.
proc qc::lang::c::wordTag {word tag txt a} {
    if {$tag ne ""} {return $tag}
    if {[string match *_t $word]} {return type}
    set p [expr {$a - 1}]
    while {$p >= 0 && [string index $txt $p] in {" " "\t"}} {incr p -1}
    if {$p >= 5 && [regexp {(?:struct|union|enum)$} [string range $txt [expr {$p - 5}] $p]]} {
        return type
    }
    set e [expr {$a + [string length $word]}]
    while {[string index $txt $e] in {" " "\t"}} {incr e}
    if {[string index $txt $e] eq "("} {
        set ls [expr {[string last \n $txt $a] + 1}]
        if {[string index $txt $ls] ni {" " "\t" "" "#"}
            && ![regexp {[=;(]} [string range $txt $ls $a-1]]} {
            return defname
        }
    }
    return ""
}

# Assinatura de struct/union/enum: o corpo inteiro (também para o nome de
# typedef depois da chave que fecha o bloco).
proc qc::lang::c::sigMore {lines L col sig E} {
    set line [lindex $lines $L]
    set from -1
    if {[regexp {\m(?:struct|union|enum)\M[^;()]*\{[ \t]*(?://.*|/\*.*)?$} $line]} {
        set from $L
    } elseif {[regexp {^[ \t]*\}[ \t]*[A-Za-z_]} $line]} {
        # "fecha-chave Nome;": procura o começo do bloco
        set depth 0
        for {set k $L} {$k >= 0 && $k > $L - 300} {incr k -1} {
            set c [regsub -all {"(?:[^"\\]|\\.)*"|//.*$} [lindex $lines $k] ""]
            incr depth [expr {[regexp -all {\}} $c] - [regexp -all {\{} $c]}]
            if {$depth <= 0} {set from $k; break}
        }
        if {$from < 0} {return [list $sig $E]}
    } else {
        return [list $sig $E]
    }
    regexp {^[ \t]*} [lindex $lines $from] base
    set bl [string length $base]
    set out {}
    set depth 0
    set k $from
    while {$k < [llength $lines]} {
        set ln [lindex $lines $k]
        set c [regsub -all {"(?:[^"\\]|\\.)*"|//.*$} $ln ""]
        incr depth [expr {[regexp -all {\{} $c] - [regexp -all {\}} $c]}]
        if {[llength $out] <= 40} {
            if {[string range $ln 0 $bl-1] eq $base} {set ln [string range $ln $bl end]}
            lappend out [string map {\t "    "} [string trimright $ln]]
        }
        if {$depth <= 0 && $k > $from} {break}
        incr k
    }
    if {[llength $out] > 41} {lappend out "    …"}
    return [list [join $out \n] [expr {max($E, $k)}]]
}

# hook defsAt: "x.nome" / "p->nome": o campo do tipo de x (cadeias
# a.b->c); sem saber o tipo, os campos com esse nome nos arquivos
# conhecidos. Fora disso, a busca normal (que inclui os headers).
proc qc::lang::c::defsAt {name at} {
    set before [$::qc::ed get "$at linestart" $at]
    lassign [memberBase $before] isMem base
    if {!$isMem} {return -}
    set ix [index]
    set key [evalChain [chain $base] $at $ix]
    set r [lmap d [membersOf $key $ix] {if {[lindex $d 2] ne $name} {continue}; set d}]
    if {[llength $r]} {return $r}
    set r {}
    dict for {own ds} [dict get $ix fields] {
        foreach d $ds {
            if {[lindex $d 2] eq $name && [lindex $d 9] eq "field"} {lappend r $d}
        }
    }
    return [expr {[llength $r] ? $r : "-"}]
}

# hook acMembers: campos depois de "x." e "p->".
proc qc::lang::c::acMembers {before} {
    lassign [memberBase $before] isMem base
    if {!$isMem} {return {}}
    set segs [chain $base]
    if {![llength $segs]} {return {}}
    set at [$::qc::ed index "insert -[string length [::qc::acPrefix]]c"]
    set ix [index]
    set key [evalChain $segs $at $ix]
    return [lsort -unique [lmap d [membersOf $key $ix] {
        if {[lindex $d 9] ne "field"} {continue}
        lindex $d 2
    }]]
}

# hook typeMembers (Ctrl+F12): campos do tipo no cursor (struct/union/enum,
# typedef, ou o tipo de uma variável/expressão).
proc qc::lang::c::typeMembers {name at} {
    set ed $::qc::ed
    set ix [index]
    set before [$ed get "$at linestart" $at]
    set key ""
    if {[regexp {\m(struct|union|enum)\s+$} $before -> kw]} {
        set key "$kw $name"
    } elseif {[dict exists $ix typedefs $name]} {
        set key [typeKey $name $ix]
    }
    if {$key eq ""} {
        set end [$ed index "$at + [string length $name]c"]
        set segs [chain [$ed get "$at linestart" $end]]
        if {[llength $segs]} {
            if {[$ed get $end] eq "("} {lset segs end 1 1}
            set key [evalChain $segs $at $ix]
        }
    }
    set ms [membersOf $key $ix]
    if {![llength $ms]} {return {}}
    set items {}
    foreach d $ms {
        set lbl [expr {[lindex $d 9] eq "enumconst" ? "constante" : "campo"}]
        set sig [string trim [lindex [split [lindex $d 5] \n] 0]]
        if {[lindex $d 9] eq "field" && [lindex $d 11] ne ""} {
            set sig "[lindex $d 2]   ([lindex $d 11])   $sig"
        }
        lappend items [list "$lbl   $sig" $d]
    }
    return [list $key $items]
}

# hook unusedSkip: só funções e variáveis static são julgadas (as outras
# podem ser usadas por outros arquivos).
proc qc::lang::c::unusedSkip {key} {
    if {$key eq "main"} {return 1}
    set text [$::qc::ed get 1.0 end-1c]
    set re [string map [list @K $key] {(?n)^[ \t]*static\M[^;\{=(]*\m@K\M}]
    return [expr {![regexp -- $re $text]}]
}

# --- execução e verificação ----------------------------------------------------

# hook command: Ctrl+R compila (com -Wall -Wextra -g, -I da pasta do
# arquivo, opções do usuário e -lm) e executa; o verificador não recebe
# as opções de ligação (-l, -L).
proc qc::lang::c::command {kind t cmd path wd} {
    switch -- $kind {
        tool {
            if {[dict get $t name] ne "cc"} {return $cmd}
            return [lmap a $cmd {
                if {[regexp {^-[lL]} $a] && $a ne $path} {continue}
                set a
            }]
        }
        run - runsel {
            set j [lsearch -exact $cmd $path]
            if {$j < 1} {return $cmd}
            set exe [lindex $cmd 0]
            set opts [lrange $cmd 1 $j-1]
            set pargs [lrange $cmd $j+1 end]
            set bin [file rootname $path]
            set comp [list $exe -Wall -Wextra -g -I$wd -o $bin $path {*}$opts -lm]
            set sh "[join [lmap a $comp {::qc::shQuote $a}]] && exec [::qc::shQuote $bin]"
            foreach a $pargs {append sh " [::qc::shQuote $a]"}
            return [list sh -c $sh]
        }
    }
    return $cmd
}

# --- formatador embutido --------------------------------------------------------
# Reindenta pelas chaves: cada "{" guarda a indentação da linha que o abriu
# (o conteúdo fica um nível adiante e o "}" volta a ela). Dentro de switch,
# o corpo de cada case/default fica um nível depois do rótulo; o corpo de
# if/for/while/else/do sem chaves, um nível depois do cabeçalho; linhas
# dentro de parênteses abertos, um nível depois da linha que os abriu.
# Linhas de pré-processador ficam como estão; comentários de bloco mantêm
# a posição relativa.
proc qc::lang::c::reformat {text} {
    set unit [string repeat " " [::qc::lget indent c]]
    set out {}
    set stack {} ;# {indentação switch? caseVisto} por chave aberta
    set par 0
    set contInd 0
    set nextInd -1 ;# corpo sem chaves: indentação da próxima linha
    set inCom 0
    set comNew 0
    set comOrig 0
    set inMacro 0
    foreach line [split [string trimright $text \n] \n] {
        regexp {^[ \t]*} $line ws
        set ow [string length [string map [list \t $unit] $ws]]
        set t [string trim $line]
        if {$inCom} {
            set ni [expr {max($comNew, $comNew + $ow - $comOrig)}]
            lappend out [expr {$t eq "" ? "" : "[string repeat " " $ni]$t"}]
            if {[string first */ $line] >= 0} {set inCom 0}
            continue
        }
        if {$inMacro || [string index $t 0] eq "#"} {
            lappend out [string trimright $line]
            set inMacro [expr {[string index $t end] eq "\\"}]
            continue
        }
        if {$t eq ""} {
            lappend out ""
            continue
        }
        set ct [regsub -all {"(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'|/\*.*?\*/} $t {""}]
        set k [string first // $ct]
        if {$k >= 0} {set ct [string trimright [string range $ct 0 $k-1]]}
        set opensCom 0
        if {[set k [string first /* $ct]] >= 0} {
            set ct [string trimright [string range $ct 0 $k-1]]
            set opensCom 1
        }
        set isCase [regexp {^(?:case\M.*|default\s*):} $ct]
        set top [lindex $stack end]
        if {$par > 0} {
            set ind $contInd
        } elseif {[string index $ct 0] eq "\}" && [llength $stack]} {
            set ind [lindex $top 0]
        } elseif {$isCase && [lindex $top 1]} {
            set ind [expr {[lindex $top 0] + 1}]
            lset stack end 2 1
        } elseif {$nextInd >= 0 && [string index $ct 0] ne "\{"} {
            set ind $nextInd
        } elseif {$nextInd >= 0} {
            set ind [expr {$nextInd - 1}]
        } else {
            set ind [expr {[llength $stack] ? [lindex $top 0] + 1 : 0}]
            if {[llength $stack] && [lindex $top 1] && [lindex $top 2]} {incr ind}
        }
        set pad [string repeat $unit $ind]
        lappend out $pad$t
        if {$opensCom && [string first */ [string range $t [string first /* $t] end]] < 0} {
            set inCom 1
            set comNew [string length $pad]
            set comOrig $ow
        }
        # chaves da linha, em ordem
        foreach {ch} [regexp -all -inline {[\{\}]} $ct] {
            if {$ch eq "\{"} {
                lappend stack [list $ind [regexp {^(?:\}\s*)?switch\M} $ct] 0]
            } elseif {[llength $stack]} {
                set stack [lrange $stack 0 end-1]
            }
        }
        set p0 $par
        incr par [expr {[regexp -all {\(} $ct] - [regexp -all {\)} $ct]}]
        if {$par < 0} {set par 0}
        if {$p0 == 0 && $par > 0} {set contInd [expr {$ind + 1}]}
        set nextInd -1
        if {$par == 0 && [regexp {^(?:\}\s*)?(?:(?:else\s+)?if|for|while)\s*\(.*\)$|^(?:\}\s*)?else$|^do$} $ct]} {
            set nextInd [expr {$ind + 1}]
        }
    }
    return [join [lmap l $out {string trimright $l}] \n]\n
}
