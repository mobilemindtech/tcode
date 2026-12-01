# Pug (antigo Jade) -- destaque, verificação e formatação embutidas, F12.
#
# Destaque: tags, .classes e #ids, atributos (valores com o destaque do
# JavaScript), palavras-chave (if, each, mixin, block, include...), linhas
# de código (- ...), código com saída (p= expr), interpolação #{...}, !{...} e
# #[tag ...], blocos com ponto (script., style., p.) com o destaque do
# JavaScript/CSS ou como texto, comentários // e //- (com o bloco indentado).
#
# F12: include/extends levam ao arquivo; +mixin à definição (também nos
# arquivos incluídos); block ao do layout. Ctrl+R compila com o pug-cli
# (npm install -g pug-cli) e mostra o HTML. Verificação embutida: mistura de
# tab e espaço, indentação que não volta a um nível anterior, parênteses e
# #{ sem fechamento. Formatação embutida: indentação de "indent" espaços por
# nível (blocos de texto/código e atributos de várias linhas mantêm a
# posição relativa).

namespace eval qc::lang::pug {
    variable RE
    # tclint-disable line-length
    # cabeçalho de bloco com ponto: tag/.classe/#id, (atributos) e "."
    set HL {(?:[A-Za-z][-\w:]*|(?=[.#][-\w]))(?:[.#][-\w]+)*(?:\((?:[^()\n]|\([^()\n]*\))*\))?}
    set dot {}
    set com {}
    # (uma alternativa por indentação do cabeçalho: até 16 espaços, depois
    # 18, 20 e 24; até 6 tabs)
    set ins {""}
    foreach k {1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 18 20 24} {lappend ins " {$k}"}
    for {set k 1} {$k <= 6} {incr k} {lappend ins "\\t{$k}"}
    foreach I $ins {
        set body [string map [list @I $I] {(?:\n(?:[ \t]*(?=\n)|@I[ \t]+[^\n]*))*}]
        lappend dot "$I$HL\\.\[ \\t\]*$body"
        lappend com "$I//-?\[^\\n\]*$body"
    }
    set RE(dot) "^(?:[join $dot |])"
    set RE(com) "^(?:[join $com |])"
    set RE(head) {^[ \t]*(?:\+[-\w.]+|[A-Za-z][-\w:]*|[.#][-\w]+)(?:[.#][-\w]+)*(?:\((?:[^()"'`]|"[^"]*"|'[^']*'|`[^`]*`|\([^()]*\))*\)?)?(?:[.#][-\w]+)*(?:&attributes\([^()\n]*\)?)?(?:!?=[^\n]*|:)?}
    set RE(kw) {^[ \t]*(?:else[ \t]+if|if|unless|else|each|for|while|case|when|default|mixin|block|append|prepend|include|extends|yield)\M[^\n]*}
    # linha que abre bloco de texto/código/comentário
    set RE(blockHead) [string map [list @HL $HL] {^[ \t]*(?:@HL\.[ \t]*$|//|-[ \t]*$)}]
    # tclint-enable line-length
    unset HL dot com ins k I body
}

# tclint-disable line-length
qc::language pug [list \
    name Pug ext {.pug .jade} comment "//-" indent 2 \
    autoPairs {() [] \{\} \"\" ''} dedentChars "" \
    indentAfter {^[ \t]*(?:(?:[A-Za-z][-\w:]*|[.#+][-\w]+)(?:[.#][-\w]+)*(?:\(.*\))?[ \t]*|.*\.[ \t]*|-[ \t]*|(?:if|else|unless|each|for|while|case|when|default|mixin|block|append|prepend)\M.*)$} \
    tokens [list \
        comment $qc::lang::pug::RE(com) \
        directive {^[ \t]*doctype\M[^\n]*} \
        pblock $qc::lang::pug::RE(dot) \
        pline $qc::lang::pug::RE(kw) \
        pcode {^[ \t]*-(?:[ \t][^\n]*)?$} \
        directive {^[ \t]*:[-\w]+(?:\([^)\n]*\))?} \
        annot {^[ \t]*\|} \
        phead $qc::lang::pug::RE(head) \
        pinterp {[#!]\{(?:[^{}\n]|\{[^{}\n]*\})*\}?} \
        pinterp {#\[[^\]\n]*\]?} \
        word {[A-Za-z_][-\w]*}] \
    embed {pblock pline pcode phead pinterp} \
    styles {tag {#e8bf6a {}} attr {#bababa {}}} \
    defPatterns {
        {^[ \t]*mixin[ \t]+([-\w]+)}
        {^[ \t]*(?:block|append|prepend)[ \t]+([-\w]+)}
        {^[ \t]*-[ \t]*(?:var|let|const)[ \t]+([A-Za-z_$][\w$]*)}
    } \
    runners {
        {name pug label "Pug (pug-cli)" exe {pug} args {-P %O %F %A}
         version {--version} versionRe {pug version: ([0-9.]+)|([0-9]+\.[0-9.]+)}
         searchHint "pug (npm install -g pug-cli)" optsHint "-O dados.json   -b pasta-base"}
    } \
    errPatterns {{(?:Pug|%F):([0-9]+):([0-9]+)}}]
# tclint-enable line-length

qc::template pug "Página" {doctype html
html(lang="pt-BR")
  head
    meta(charset="utf-8")
    title= titulo || 'Página'
    style.
      body { font-family: system-ui, sans-serif; }
  body
    mixin item(nome, ativo)
      li(class={ativo: ativo})= nome

    h1 Olá, #{usuario || 'visitante'}!
    ul
      each n, i in ['um', 'dois', 'três']
        +item(n, i === 0)
    if mensagem
      p.aviso= mensagem
    else
      p Nada de novo.
    script.
      console.log('carregado');
}

# --- destaque ------------------------------------------------------------------

proc qc::lang::pug::embed {tag str} {
    switch -- $tag {
        phead {return [lexHead $str 0]}
        pline {return [lexLine $str]}
        pcode {
            set k [string first - $str]
            set out [list [list annot $k [expr {$k + 1}]]]
            lappend out {*}[::qc::embedLex javascript [string range $str $k+1 end] [expr {$k + 1}]]
            return $out
        }
        pinterp {return [lexInterp $str 0]}
        pblock {return [lexBlock $str]}
    }
    return {}
}

# #{expr}, !{expr} ou #[tag texto]
proc qc::lang::pug::lexInterp {s base} {
    set n [string length $s]
    set closeCh [expr {[string index $s 1] eq "\[" ? "\]" : "\}"}]
    set closed [expr {$n > 2 && [string index $s end] eq $closeCh}]
    set ie [expr {$closed ? $n - 1 : $n}]
    set out [list [list annot $base [expr {$base + 2}]]]
    set inner [string range $s 2 $ie-1]
    if {$closeCh eq "\]"} {
        lappend out {*}[lexHead $inner [expr {$base + 2}]]
    } else {
        lappend out {*}[::qc::embedLex javascript $inner [expr {$base + 2}]]
    }
    if {$closed} {lappend out [list annot [expr {$base + $ie}] [expr {$base + $n}]]}
    return $out
}

# Cabeçalho de tag: +mixin, tag, .classe, #id, (atributos), &attributes,
# = / != expressão, ":" (expansão), "." (bloco de texto).
proc qc::lang::pug::lexHead {s base} {
    set out {}
    set n [string length $s]
    regexp -indices {^[ \t]*} $s ws
    set p [expr {[lindex $ws 1] + 1}]
    set mixin 0
    if {[regexp -indices -start $p {\A\+[-\w.]+} $s r]} {
        lappend out [list builtin [expr {$base + [lindex $r 0]}] [expr {$base + [lindex $r 1] + 1}]]
        set p [expr {[lindex $r 1] + 1}]
        set mixin 1
    } elseif {[regexp -indices -start $p {\A[A-Za-z][-\w:]*} $s r]} {
        lappend out [list tag [expr {$base + [lindex $r 0]}] [expr {$base + [lindex $r 1] + 1}]]
        set p [expr {[lindex $r 1] + 1}]
    }
    while {$p < $n} {
        if {[regexp -indices -start $p {\A[.#][-\w]+} $s r]} {
            lappend out [list type [expr {$base + [lindex $r 0]}] [expr {$base + [lindex $r 1] + 1}]]
            set p [expr {[lindex $r 1] + 1}]
        } elseif {[string index $s $p] eq "("} {
            # +mixin(argumentos): JavaScript; tag(atributos)
            set e [parenEnd $s $p]
            if {$mixin} {
                lappend out {*}[::qc::embedLex javascript [string range $s $p $e-1] [expr {$base + $p}]]
                set mixin 0
            } else {
                lappend out {*}[lexAttrs $s [expr {$p + 1}] [expr {[string index $s $e-1] eq ")" ? $e - 1 : $e}] $base]
            }
            set p $e
        } elseif {[regexp -indices -start $p {\A&attributes} $s r]} {
            lappend out [list builtin [expr {$base + [lindex $r 0]}] [expr {$base + [lindex $r 1] + 1}]]
            set p [expr {[lindex $r 1] + 1}]
            if {[string index $s $p] eq "("} {
                set e [parenEnd $s $p]
                lappend out {*}[::qc::embedLex javascript [string range $s $p $e-1] [expr {$base + $p}]]
                set p $e
            }
        } elseif {[regexp -indices -start $p {\A!?=} $s r]} {
            set e [expr {[lindex $r 1] + 1}]
            lappend out [list annot [expr {$base + $p}] [expr {$base + $e}]]
            lappend out {*}[::qc::embedLex javascript [string range $s $e end] [expr {$base + $e}]]
            break
        } elseif {[string index $s $p] in {: .}} {
            lappend out [list annot [expr {$base + $p}] [expr {$base + $p + 1}]]
            incr p
        } else {
            break
        }
    }
    return $out
}

# Fim (exclusivo) dos parênteses que abrem em p (strings respeitadas).
proc qc::lang::pug::parenEnd {s p} {
    set n [string length $s]
    set d 0
    for {set k $p} {$k < $n} {incr k} {
        set c [string index $s $k]
        if {$c eq "("} {
            incr d
        } elseif {$c eq ")"} {
            if {[incr d -1] == 0} {return [expr {$k + 1}]}
        } elseif {$c in {\" ' `}} {
            for {incr k} {$k < $n && [string index $s $k] ne $c} {incr k} {
                if {[string index $s $k] eq "\\"} {incr k}
            }
        }
    }
    return $n
}

# Atributos s[a, e): valores com o destaque do JavaScript; nomes (antes de
# = ou !=) como atributos.
proc qc::lang::pug::lexAttrs {s a e base} {
    set inner [string range $s $a $e-1]
    # (o "class" do JavaScript não define o nome seguinte aqui)
    set js [lmap r [::qc::embedLex javascript $inner [expr {$base + $a}]] {
        if {[lindex $r 0] eq "defname"} {continue}
        set r
    }]
    set strs {}
    foreach r $js {
        if {[lindex $r 0] eq "string"} {lappend strs [lrange $r 1 2]}
    }
    set holes {}
    set names {}
    foreach {- g} [regexp -all -inline -indices {(?:^|[\s,])([^\s,()=!'"`]+)(?=\s*!?=(?!=))} $inner] {
        set na [expr {$base + $a + [lindex $g 0]}]
        set inStr 0
        foreach st $strs {
            if {$na >= [lindex $st 0] && $na < [lindex $st 1]} {set inStr 1}
        }
        if {$inStr} {continue}
        set ne [expr {$base + $a + [lindex $g 1] + 1}]
        lappend holes [list $na $ne]
        lappend names [list attr $na $ne]
    }
    # booleanos sem valor: input(checked disabled)
    foreach {- g} [regexp -all -inline -indices {(?:^|[\s,])([A-Za-z][-\w:]*)(?=\s*(?:[,)]|$))} $inner] {
        set na [expr {$base + $a + [lindex $g 0]}]
        set inStr 0
        foreach st $strs {
            if {$na >= [lindex $st 0] && $na < [lindex $st 1]} {set inStr 1}
        }
        if {$inStr || [regexp {^(?:true|false|null|undefined)$} [string range $inner {*}$g]]} {continue}
        if {[regexp {=\s*$} [string range $inner 0 [lindex $g 0]-1]]} {continue}
        set ne [expr {$base + $a + [lindex $g 1] + 1}]
        lappend holes [list $na $ne]
        lappend names [list attr $na $ne]
    }
    set holes [lsort -integer -index 0 $holes]
    return [concat [::qc::lang::html::cutRanges $js $holes] $names]
}

# Linhas com palavra-chave: if/each/... (expressão em JavaScript), mixin e
# block (nome), include/extends (caminho).
proc qc::lang::pug::lexLine {s} {
    regexp -indices {^[ \t]*((?:else[ \t]+if|[a-z]+))} $s -> k
    lassign $k ka kz
    set kw [string range $s $ka $kz]
    set out [list [list keyword $ka [expr {$kz + 1}]]]
    set p [expr {$kz + 1}]
    switch -- $kw {
        mixin - block - append - prepend {
            if {[regexp -indices -start $p {\A[ \t]+([-\w]+)} $s -> nm]} {
                lappend out [list defname [lindex $nm 0] [expr {[lindex $nm 1] + 1}]]
                set p [expr {[lindex $nm 1] + 1}]
                if {$kw eq "mixin"} {
                    lappend out {*}[::qc::embedLex javascript [string range $s $p end] $p]
                }
            }
        }
        include - extends {
            if {[regexp -indices -start $p {\A:[-\w]+} $s r]} {
                lappend out [list directive [lindex $r 0] [expr {[lindex $r 1] + 1}]]
                set p [expr {[lindex $r 1] + 1}]
            }
            if {[regexp -indices -start $p {\A[ \t]+(\S.*)$} $s -> r]} {
                lappend out [list string [lindex $r 0] [expr {[lindex $r 1] + 1}]]
            }
        }
        else - default - yield {}
        default {
            lappend out {*}[::qc::embedLex javascript [string range $s $p end] $p]
        }
    }
    return $out
}

# Bloco com ponto: cabeçalho e corpo (JavaScript em script., CSS em style.,
# texto com interpolação nos demais).
proc qc::lang::pug::lexBlock {s} {
    set nl [string first \n $s]
    set head [expr {$nl < 0 ? $s : [string range $s 0 $nl-1]}]
    set out [lexHead $head 0]
    if {$nl < 0} {return $out}
    set body [string range $s $nl end]
    set tg ""
    regexp {^[ \t]*([A-Za-z][-\w:]*)} $head -> tg
    switch -- $tg {
        script {
            set lang javascript
            if {[regexp {type\s*=\s*["'][^"']*(?:template|html)} $head]} {set lang ""}
        }
        style {set lang css}
        default {set lang ""}
    }
    if {$lang ne ""} {
        lappend out {*}[::qc::embedLex $lang $body $nl]
    } else {
        foreach r [regexp -all -inline -indices {[#!]\{(?:[^{}\n]|\{[^{}\n]*\})*\}?|#\[[^\]\n]*\]?} $body] {
            lassign $r a z
            lappend out {*}[lexInterp [string range $body $a $z] [expr {$nl + $a}]]
        }
    }
    return $out
}

# --- verificação e formatação --------------------------------------------------

# Parênteses abertos menos fechados (fora de strings).
proc qc::lang::pug::parenDelta {line} {
    set line [regsub -all {"(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'|`[^`]*`} $line ""]
    return [expr {[regexp -all {\(} $line] - [regexp -all {\)} $line]}]
}

# Linhas classificadas: {indentação texto tipo}, tipo = blank, body (dentro
# de bloco de texto/código/comentário), cont (continuação de atributos),
# line. Para body/cont, o 4º elemento é o índice da linha que abriu.
proc qc::lang::pug::classify {text} {
    variable RE
    set out {}
    set block -1 ;# indentação do cabeçalho do bloco aberto
    set blockLine -1
    set paren 0
    set parenLine -1
    set i 0
    foreach line [split $text \n] {
        regexp {^[ \t]*} $line ws
        set ind [string length $ws]
        set t [string trim $line]
        if {$t eq ""} {
            lappend out [list $ind "" blank -1]
        } elseif {$paren > 0} {
            lappend out [list $ind $t cont $parenLine]
            incr paren [parenDelta $t]
        } elseif {$block >= 0 && $ind > $block} {
            lappend out [list $ind $t body $blockLine]
        } else {
            set block -1
            lappend out [list $ind $t line -1]
            if {[regexp -- $RE(blockHead) $line]} {
                set block $ind
                set blockLine $i
            } elseif {![string match |* $t] && ![string match //* $t]} {
                regexp {^[^ \t(]*(?:\((?:[^()"']|"[^"]*"|'[^']*'|\([^()]*\))*\)?)?} $t head
                set paren [parenDelta $head]
                if {$paren > 0} {set parenLine $i}
            }
        }
        incr i
    }
    variable openParen [expr {$paren > 0 ? $parenLine : -1}]
    return $out
}

proc qc::lang::pug::lint {text} {
    set probs {}
    set unit ""
    set stack {0}
    set n 0
    set cls [classify $text]
    foreach c $cls line [split $text \n] {
        incr n
        lassign $c ind t kind
        if {$kind eq "blank"} {continue}
        regexp {^[ \t]*} $line ws
        if {[string first \t $ws] >= 0 && [string first " " $ws] >= 0} {
            lappend probs [list $n 1 "mistura de tab e espaço na indentação"]
        } elseif {$ws ne "" && $kind eq "line"} {
            set u [expr {[string index $ws 0] eq "\t" ? "tab" : "espaço"}]
            if {$unit eq ""} {
                set unit $u
            } elseif {$u ne $unit} {
                lappend probs [list $n 1 "indentação com $u (o arquivo usa $unit)"]
            }
        }
        if {$kind ne "line"} {continue}
        if {$ind > [lindex $stack end]} {
            lappend stack $ind
        } else {
            while {[llength $stack] > 1 && [lindex $stack end] > $ind} {
                set stack [lrange $stack 0 end-1]
            }
            if {[lindex $stack end] != $ind} {
                lappend probs [list $n 1 "indentação não corresponde a nenhum nível anterior"]
                lappend stack $ind
            }
        }
        if {[regexp -indices {[#!]\{[^\}]*$} $t r] && ![string match //* $t]} {
            lappend probs [list $n [expr {$ind + [lindex $r 0] + 1}] "#\{ sem \}"]
        }
    }
    # parênteses de atributos sem fechamento no fim do arquivo
    variable openParen
    if {$openParen >= 0} {lappend probs [list [expr {$openParen + 1}] 1 "( sem )"]}
    return $probs
}

# Indentação de "indent" espaços por nível.
proc qc::lang::pug::reformat {text} {
    set w [::qc::lget indent pug]
    set lines [split [string trimright $text] \n]
    set cls [classify [join $lines \n]]
    set out {}
    set stack {} ;# {indentação original, nova}
    set newOf {} ;# nova indentação de cada linha
    # menor indentação do corpo de cada bloco
    set bmin [dict create]
    foreach c $cls {
        lassign $c ind t kind from
        if {$kind eq "body"} {
            if {![dict exists $bmin $from] || $ind < [dict get $bmin $from]} {dict set bmin $from $ind}
        }
    }
    foreach c $cls line $lines {
        lassign $c ind t kind from
        switch -- $kind {
            blank {
                lappend out ""
                lappend newOf 0
                continue
            }
            body {
                set ni [expr {[lindex $newOf $from] + $w + $ind - [dict get $bmin $from]}]
            }
            cont {
                set oi [lindex $cls $from 0]
                set ni [expr {[lindex $newOf $from] + max(0, $ind - $oi)}]
                if {$ind <= $oi && ![string match )* $t]} {set ni [expr {[lindex $newOf $from] + $w}]}
            }
            default {
                while {[llength $stack] && [lindex $stack end 0] > $ind} {
                    set stack [lrange $stack 0 end-1]
                }
                if {[llength $stack] && [lindex $stack end 0] == $ind} {
                    set ni [lindex $stack end 1]
                } else {
                    set ni [expr {[llength $stack] ? [lindex $stack end 1] + $w : 0}]
                    lappend stack [list $ind $ni]
                }
            }
        }
        lappend out [string repeat " " $ni]$t
        lappend newOf $ni
    }
    return [join $out \n]\n
}

# --- navegação -------------------------------------------------------------------

# Caminho de include/extends (sem extensão: .pug; "/..." a partir da pasta
# aberta ou da pasta do arquivo).
proc qc::lang::pug::resolve {v from} {
    set v [string trim $v "\"' \t"]
    if {$v eq ""} {return ""}
    if {[file extension $v] eq ""} {append v .pug}
    if {[string index $v 0] eq "/"} {
        set bases [list [file dirname $from]]
        if {$::qc::cfg(folder) ne ""} {set bases [linsert $bases 0 $::qc::cfg(folder)]}
        foreach b $bases {
            set p [file join $b [string trimleft $v /]]
            if {[file isfile $p]} {return [file normalize $p]}
        }
        return ""
    }
    set p [file join [file dirname $from] $v]
    return [expr {[file isfile $p] ? [file normalize $p] : ""}]
}

proc qc::lang::pug::defsAt {name at} {
    set ed $::qc::ed
    set line [$ed get "$at linestart" "$at lineend"]
    if {[regexp {^[ \t]*(?:include|extends)(?::[-\w]+)?[ \t]+(\S.*)$} $line -> v]} {
        set f $::qc::TB($ed,file)
        if {$f eq ""} {set f [file join [pwd] x.pug]}
        set p [resolve $v $f]
        if {$p ne ""} {return [list [list $p "" [file tail $p] 1 0 $p "" "" ""]]}
    }
    return -
}

# hook importFiles: arquivos de include/extends, recursivamente (até 60).
proc qc::lang::pug::importFiles {text file} {
    if {$file eq ""} {return {}}
    set seen [dict create $file 1]
    set queue [list [list $text $file]]
    set out {}
    while {[llength $queue] && [llength $out] < 60} {
        lassign [lindex $queue 0] txt f
        set queue [lrange $queue 1 end]
        foreach {- v} [regexp -all -inline -line {^[ \t]*(?:include|extends)(?::[-\w]+)?[ \t]+(\S.*)$} $txt] {
            set p [resolve $v $f]
            if {$p eq "" || [dict exists $seen $p] || [file extension $p] ni {.pug .jade}} {continue}
            dict set seen $p 1
            lappend out $p
            if {![catch {::qc::readFile $p} t2]} {lappend queue [list $t2 $p]}
        }
    }
    return $out
}

proc qc::lang::pug::unusedSkip {key} {
    return 1
}

# hook command: o pug-cli lê da entrada padrão e escreve o HTML na saída.
proc qc::lang::pug::command {kind t cmd path wd} {
    if {$kind ni {run runsel}} {return $cmd}
    set j [lsearch -exact $cmd $path]
    if {$j < 1} {return $cmd}
    set sh [join [lmap a [lrange $cmd 0 $j-1] {::qc::shQuote $a}]]
    append sh " < [::qc::shQuote $path]"
    return [list sh -c $sh]
}
