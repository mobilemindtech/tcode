# JSON -- destaque, formatador e verificador embutidos (sem dependências).
#
# Aceita também comentários (// e /* */) e vírgulas sobrando, como nos
# arquivos de configuração (.jsonc, tsconfig.json, settings.json do VS Code):
# o formatador os mantém e o verificador aponta a vírgula sobrando como
# erro no .json e como aviso no .jsonc.

# tclint-disable line-length
qc::language json {
    name       JSON
    closeFormat indent
    ext        {.json .jsonc .geojson .webmanifest .babelrc .eslintrc}
    comment    //
    indent     2
    indentAfter {[\{\[]\s*$}
    dedentChars "\}\]"
    autoPairs  {[] \{\} \"\"}
    rainbow    1
    tokens {
        comment {//[^\n]*}
        comment {/\*(?:[^*]|\*(?!/))*(?:\*/)?}
        key     {"(?:[^"\\\n]|\\.)*"(?=[ \t]*:)}
        string  {"(?:[^"\\\n]|\\.)*"?}
        number  {-?\m(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][-+]?[0-9]+)?\M}
        word    {[A-Za-z_][A-Za-z0-9_]*}
        brace   {[][{}]}
    }
    words { constant {true false null} }
    styles { key {#9876aa {}} }
    runHint "Ctrl+R: verificar"
}
# tclint-enable line-length

namespace eval qc::lang::json {
    # um token por alternativa; o que sobrar entre eles é caractere inválido
    variable tokRe {[ \t\r\n]+|//[^\n]*|/\*(?:[^*]|\*(?!/))*(?:\*/)?|"(?:[^"\\\n]|\\.)*"?|-?[0-9][0-9.eE+-]*|[A-Za-z_][A-Za-z0-9_]*|[][{}:,]}
    variable numRe {^-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][-+]?[0-9]+)?$}
}

# Tokens {tipo texto início fim} de text; tipo: ws com str num lit punct bad.
proc qc::lang::json::tokens {text} {
    variable tokRe
    set out {}
    set pos 0
    foreach r [regexp -all -inline -indices -- $tokRe $text] {
        lassign $r a z
        if {$a > $pos} {
            lappend out [list bad [string range $text $pos $a-1] $pos [expr {$a - 1}]]
        }
        set s [string range $text $a $z]
        switch -glob -- $s {
            [\ \t\r\n]* {set k ws}
            //* - /\** {set k com}
            \"* {set k str}
            [-0-9]* {set k num}
            [A-Za-z_]* {set k lit}
            default {set k punct}
        }
        lappend out [list $k $s $a $z]
        set pos [expr {$z + 1}]
    }
    if {$pos < [string length $text]} {
        lappend out [list bad [string range $text $pos end] $pos [expr {[string length $text] - 1}]]
    }
    return $out
}

# Começo de cada linha (para converter posição em linha/coluna).
proc qc::lang::json::lineStarts {text} {
    set starts {0}
    foreach r [regexp -all -inline -indices \n $text] {
        lappend starts [expr {[lindex $r 0] + 1}]
    }
    return $starts
}

proc qc::lang::json::lineCol {starts pos} {
    set L [lsearch -bisect -integer $starts $pos]
    return [list [expr {$L + 1}] [expr {$pos - [lindex $starts $L] + 1}]]
}

# Analisa text: devolve {problemas}, cada um {linha coluna mensagem aviso?}.
# Para no primeiro erro de sintaxe (o resto não seria confiável). Avisos:
# chaves repetidas no mesmo objeto; vírgula sobrando (aviso em .jsonc).
proc qc::lang::json::check {text {trailingOk 0}} {
    variable numRe
    set starts [lineStarts $text]
    set probs {}
    set stack {} ;# {tipo chaves} dos objetos/listas abertos
    set expect value ;# value key colon sep end
    set lastComma -1
    foreach tk [tokens $text] {
        lassign $tk k s a
        if {$k in {ws com}} {continue}
        set where [lineCol $starts $a]
        set err ""
        if {$k eq "bad"} {
            set err "caractere inesperado: [string range $s 0 0]"
        } elseif {$k eq "str" && ([string length $s] < 2
                || ![regexp {^"(?:[^"\\]|\\.)*"$} $s])} {
            set err "texto sem aspas de fechamento"
        } elseif {$k eq "str" && [regexp {\\(?:[^"\\/bfnrtu]|u(?![0-9a-fA-F]{4}))} $s]} {
            set err "sequência de escape inválida"
        } elseif {$k eq "num" && ![regexp $numRe $s]} {
            set err "número inválido: $s"
        } elseif {$k eq "lit" && $s ni {true false null}} {
            set err "valor inválido: $s (use true, false, null ou um texto entre aspas)"
        }
        if {$err ne ""} {
            lappend probs [list {*}$where $err]
            return $probs
        }
        switch -- $expect {
            value - key {
                if {$s in {\} \]}} {
                    set top [lindex $stack end 0]
                    set want [expr {$top eq "obj" ? "\}" : "\]"}]
                    if {$s ne $want || ![llength $stack]} {
                        lappend probs [list {*}$where "fechamento inesperado: $s"]
                        return $probs
                    }
                    if {$lastComma >= 0} {
                        lappend probs [list {*}[lineCol $starts $lastComma] \
                            "vírgula sobrando antes de $s" $trailingOk]
                        if {!$trailingOk} {return $probs}
                    } elseif {$expect eq "value" && $top ne "arr"} {
                        lappend probs [list {*}$where "valor esperado antes de $s"]
                        return $probs
                    }
                    set stack [lrange $stack 0 end-1]
                    set expect [expr {[llength $stack] ? "sep" : "end"}]
                    set lastComma -1
                    continue
                }
                set lastComma -1
                if {$expect eq "key"} {
                    if {$k ne "str"} {
                        lappend probs [list {*}$where "nome (texto entre aspas) esperado, encontrado: $s"]
                        return $probs
                    }
                    set d [lindex $stack end 1]
                    if {[dict exists $d $s]} {
                        lappend probs [list {*}$where \
                            "chave repetida $s (a anterior está na linha [dict get $d $s])" 1]
                    }
                    dict set d $s [lindex $where 0]
                    lset stack end 1 $d
                    set expect colon
                    continue
                }
                if {$s eq "\{"} {
                    lappend stack [list obj {}]
                    set expect key
                } elseif {$s eq "\["} {
                    lappend stack [list arr {}]
                    set expect value
                } elseif {$k eq "punct"} {
                    lappend probs [list {*}$where "valor esperado, encontrado: $s"]
                    return $probs
                } else {
                    set expect [expr {[llength $stack] ? "sep" : "end"}]
                }
            }
            colon {
                if {$s ne ":"} {
                    lappend probs [list {*}$where "\":\" esperado depois do nome, encontrado: $s"]
                    return $probs
                }
                set expect value
            }
            sep {
                set top [lindex $stack end 0]
                if {$s eq ","} {
                    set expect [expr {$top eq "obj" ? "key" : "value"}]
                    set lastComma $a
                } elseif {($s eq "\}" && $top eq "obj") || ($s eq "\]" && $top eq "arr")} {
                    set stack [lrange $stack 0 end-1]
                    set expect [expr {[llength $stack] ? "sep" : "end"}]
                } else {
                    set want [expr {$top eq "obj" ? "\"," ou \"\}\"" : "\"," ou \"\]\""}]
                    lappend probs [list {*}$where "esperado $want, encontrado: $s"]
                    return $probs
                }
            }
            end {
                lappend probs [list {*}$where "conteúdo depois do fim do documento: $s"]
                return $probs
            }
        }
    }
    if {$expect ne "end"} {
        set where [lineCol $starts [string length [string trimright $text]]]
        set what [expr {[llength $stack] ? "faltam [llength $stack] fechamento(s)" : "documento vazio"}]
        if {[string trim $text] eq ""} {return $probs}
        lappend probs [list {*}$where "fim inesperado: $what"]
    }
    return $probs
}

proc qc::lang::json::trailingOk {} {
    return [expr {[string tolower [file extension $::qc::file]] eq ".jsonc"}]
}

proc qc::lang::json::lint {text} {
    return [check $text [trailingOk]]
}

# Formatador: valida e reindenta (indent espaços por nível), mantendo os
# comentários, a ordem das chaves e os números como estão. Objetos e listas
# vazios ficam numa linha ({} e []). Vírgulas sobrando são retiradas.
proc qc::lang::json::reformat {text} {
    foreach p [check $text 1] {
        lassign $p l c msg warn
        if {$warn ne "1"} {error "linha $l, coluna $c: $msg"}
    }
    set ind [string repeat " " [::qc::lget indent json]]
    set toks [tokens $text]
    # tokens significativos e, para cada um, se havia quebra de linha antes
    set sig {}
    set nlBefore 0
    foreach tk $toks {
        lassign $tk k s
        if {$k eq "ws"} {
            if {[string first \n $s] >= 0} {set nlBefore 1}
            continue
        }
        lappend sig [list $k $s $nlBefore]
        set nlBefore [expr {$k eq "com" && [string match //* $s]}]
    }
    set lines {}
    set cur ""
    set lvl 0
    set needNl 0
    set n [llength $sig]
    for {set i 0} {$i < $n} {incr i} {
        lassign [lindex $sig $i] k s nl
        if {$k eq "com"} {
            if {!$nl && [string trim $cur] eq "" && [llength $lines]} {
                # comentário no fim da linha anterior (depois da vírgula)
                lset lines end "[lindex $lines end] $s"
            } elseif {!$nl && [string trim $cur] ne ""} {
                append cur " $s"
            } else {
                if {[string trim $cur] ne ""} {
                    lappend lines $cur
                    set cur [string repeat $ind $lvl]
                }
                append cur $s
            }
            if {[string match //* $s] || $nl} {set needNl 1}
            continue
        }
        if {$needNl && [string trim $cur] ne "" && $s ni {, :}} {
            lappend lines $cur
            set cur [string repeat $ind $lvl]
        }
        set needNl 0
        # próximo token que não é comentário
        set j [expr {$i + 1}]
        while {$j < $n && [lindex $sig $j 0] eq "com"} {incr j}
        set nx [lindex $sig $j 1]
        switch -- $s {
            "\{" - "\[" {
                set close [expr {$s eq "\{" ? "\}" : "\]"}]
                if {$nx eq $close && $j == $i + 1} {
                    append cur $s$close
                    set i $j
                } else {
                    append cur $s
                    lappend lines $cur
                    incr lvl
                    set cur [string repeat $ind $lvl]
                }
            }
            "\}" - "\]" {
                incr lvl -1
                if {[string trim $cur] ne ""} {lappend lines $cur}
                set cur [string repeat $ind $lvl]$s
            }
            "," {
                # vírgula sobrando: some
                if {$nx in {\} \]}} {continue}
                append cur ,
                lappend lines $cur
                set cur [string repeat $ind $lvl]
            }
            ":" {append cur ": "}
            default {append cur $s}
        }
    }
    if {[string trim $cur] ne ""} {lappend lines $cur}
    return [join [lmap l $lines {string trimright $l}] \n]\n
}

# Ctrl+R: não há o que executar; verifica o documento.
proc qc::lang::json::run {selOnly} {
    ::qc::lint
}
