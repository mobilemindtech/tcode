# CSS -- destaque e formatação (prettier, se instalado; senão o embutido,
# que reindenta pelas chaves). Também é a linguagem do conteúdo de <style>
# e do atributo style="..." no HTML/GSP.

# tclint-disable line-length
qc::language css {
    name     CSS
    closeFormat indent
    ext      {.css}
    comment  /*
    commentEnd */
    indent   2
    autoPairs {() [] \{\} \"\" ''}
    tokens {
        comment   {/\*(?:[^*]|\*(?!/))*(?:\*/)?}
        string    {"(?:[^"\\\n]|\\.)*"?|'(?:[^'\\\n]|\\.)*'?}
        directive {@[-A-Za-z]+}
        number    {#[0-9a-fA-F]{3,8}(?![-\w])(?=[^\n\{]*(?:[;\}]|$))}
        number    {(?:\m[0-9]+(?:\.[0-9]+)?|\.[0-9]+)(?:%|[A-Za-z]+\M)?}
        var       {--[-\w]+}
        prop      {(?:^|[\{;])[ \t]*(-?[A-Za-z][-A-Za-z0-9]*)[ \t]*:(?![^\n;\{\}]*\{)}
        annot     {::?[A-Za-z][-\w]*(?:\([^()\n]*\))?(?=[^;\{\}\n]*\{|[^;\{\}\n]*,[ \t]*$)}
        keyword   {!important\M}
        type      {[.#][-A-Za-z_][-\w]*}
        word      {-?[A-Za-z_][-\w]*}
        brace     {[][{}()]}
    }
    words {
        tag {
            html body div span a p ul ol li dl dt dd h1 h2 h3 h4 h5 h6 img
            nav header footer main section article aside form input button
            select option textarea label table thead tbody tfoot tr td th
            pre code blockquote hr br em strong small figure figcaption video
            audio canvas svg iframe details summary dialog fieldset legend
        }
        constant {
            none auto inherit initial unset revert normal bold italic block
            inline inline-block flex inline-flex grid inline-grid contents
            absolute relative fixed sticky static hidden visible scroll
            center left right top bottom middle solid dashed dotted
            transparent currentColor nowrap wrap pointer uppercase lowercase
            ease ease-in ease-out ease-in-out linear infinite both forwards
            column row space-between space-around space-evenly stretch
            border-box content-box cover contain repeat no-repeat
        }
        builtin {
            url rgb rgba hsl hsla hwb lab lch oklch var calc min max clamp
            env attr linear-gradient radial-gradient conic-gradient
            repeating-linear-gradient translate translateX translateY rotate
            scale skew matrix minmax repeat fit-content cubic-bezier steps
        }
    }
    styles {
        prop {#9cdcfe {}}
        tag  {#e8bf6a {}}
    }
    defPatterns {
        {(?:^|[\s,>+~\}])[.#]([-A-Za-z_][-\w]*)(?=[^;\{\}\n]*\{)}
        {(--[-\w]+)[ \t]*:}
        {@keyframes[ \t]+([-\w]+)}
    }
    formatters {
        {name prettier label prettier exe {prettier} args {%F} output stdout}
    }
}
# tclint-enable line-length

namespace eval qc::lang::css {}

# Reindentação pelas chaves. Comentários de várias linhas mantêm a posição
# relativa; continuação de uma declaração (linha anterior sem ";", "{" ou
# "}" dentro de um bloco) ganha um nível a mais.
proc qc::lang::css::reformat {text} {
    set w [string repeat " " [::qc::lget indent css]]
    set out {}
    set depth 0
    set inCom 0
    set comBase {} ;# {indentação original, nova} da linha que abriu o comentário
    set prev ""
    foreach line [split [string trimright $text \n] \n] {
        set line [string trimright $line]
        set t [string trimleft $line]
        set oi [expr {[string length $line] - [string length $t]}]
        if {$inCom} {
            lassign $comBase bo bn
            if {$t eq ""} {
                lappend out ""
            } else {
                lappend out [string repeat " " [expr {max(0, $bn + $oi - $bo)}]]$t
            }
            if {[string first */ $line] >= 0} {
                set inCom 0
                set line [string range $line [expr {[string first */ $line] + 2}] end]
                set t [string trim $line]
                # resto da linha depois do comentário: só conta as chaves
                incr depth [braceDelta $t]
                if {$t ne ""} {set prev $t}
            }
            continue
        }
        if {$t eq ""} {
            lappend out ""
            continue
        }
        set lead 0
        regexp {^\}+} $t m
        if {[info exists m]} {
            set lead [string length $m]
            unset m
        }
        set d [expr {max(0, $depth - $lead)}]
        set cont [expr {$depth > 0 && $lead == 0 && $prev ne ""
            && ![regexp {(?:[;\{\}]|\*/)$} $prev] && ![string match /\** $t]}]
        set ind [string repeat $w [expr {$d + $cont}]]
        lappend out $ind$t
        # comentário que não fecha na linha
        set code [regsub -all {/\*(?:[^*]|\*(?!/))*\*/} [regsub -all {"(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'} $t {""}] ""]
        set k [string first /* $code]
        if {$k >= 0} {
            set inCom 1
            set comBase [list $oi [string length $ind]]
            set code [string range $code 0 [expr {$k - 1}]]
        }
        incr depth [braceDelta $code]
        if {$depth < 0} {set depth 0}
        set c [string trim $code]
        if {$c ne ""} {set prev $c}
    }
    return [join $out \n]\n
}

# Chaves abertas menos fechadas, fora de strings e comentários.
proc qc::lang::css::braceDelta {s} {
    set s [regsub -all {"(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'|/\*(?:[^*]|\*(?!/))*\*/} $s ""]
    return [expr {[regexp -all {\{} $s] - [regexp -all {\}} $s]}]
}
