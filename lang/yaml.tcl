# YAML -- destaque, formatação e verificação.
#
# Verificador: yamllint, se instalado; senão um script Python com o PyYAML
# (erros de sintaxe com linha/coluna e chaves repetidas); sem Python, o
# verificador embutido (tabs na indentação, chaves repetidas).
# Formatador: yamlfmt ou prettier, se instalados; senão o embutido, que só
# reindenta (níveis de "indent" espaços, "-   " vira "- ") e tira espaços no
# fim das linhas, sem mexer no conteúdo dos blocos | e >.

# tclint-disable line-length
qc::language yaml {
    name       YAML
    ext        {.yaml .yml}
    comment    #
    indent     2
    indentAfter {(?::|^[ \t]*-)[ \t]*(?:[|>][-+0-9]*)?[ \t]*(?:#.*)?$}
    dedentChars "\}\]"
    autoPairs  {[] \{\} \"\"}
    quoteAtWordStart 1
    tokens {
        comment   {(?:^|[ \t])(#[^\n]*)}
        directive {^(?:%[^\n]*|---(?=[ \t\n]|$)|\.\.\.(?=[ \t\n]|$))}
        key       {^[ \t]*(?:-[ \t]+)*("(?:[^"\\\n]|\\.)*"|'(?:[^'\n]|'')*')[ \t]*:(?=[ \t]|$)}
        key       {^[ \t]*(?:-[ \t]+)*([^-?:,\[\]\{\}#&*!|>'"%@` \t\n](?:[^:#\n]*[^:# \t\n])?)[ \t]*:(?=[ \t]|$)}
        string    {"(?:[^"\\]|\\.)*"?}
        string    {'(?:[^']|'')*'?}
        var       {[&*][A-Za-z0-9_][-A-Za-z0-9_./]*}
        annot     {![-!A-Za-z0-9_./:<>]*}
        option    {[|>][-+0-9]*(?=[ \t]*(?:#[^\n]*)?$)}
        constant  {(?:^|[ \t:\[,])((?:[Tt]rue|TRUE|[Ff]alse|FALSE|[Nn]ull|NULL|~|[Yy]es|[Nn]o|[Oo]n|[Oo]ff|[-+]?\.(?:inf|Inf|INF)|\.(?:nan|NaN|NAN)))(?=[ \t]*(?:$|#|,|\]|\}))}
        number    {(?:^|[ \t:\[,])([-+]?(?:0x[0-9a-fA-F]+|0o[0-7]+|[0-9][0-9_]*(?:\.[0-9]*)?(?:[eE][-+]?[0-9]+)?|\.[0-9]+))(?=[ \t]*(?:$|#|,|\]|\}))}
        word      {[A-Za-z_][A-Za-z0-9_-]*}
        brace     {[][{}]}
    }
    styles { key {#cc7832 {}} }
    runHint "Ctrl+R: verificar"
    defPatterns {{^([A-Za-z_][A-Za-z0-9_-]*)[ \t]*:(?:[ \t]|$)} {&([A-Za-z_][A-Za-z0-9_-]*)}}
    linters {
        {name yamllint label yamllint exe {yamllint} args {-f parsable %C %F}
         config {.yamllint .yamllint.yaml .yamllint.yml} configArg {-c %P}
         errPatterns {{%F:([0-9]+):([0-9]+):}} warnRe {\[warning\]} errRe {\[error\]}}
        {name pyyaml label "PyYAML" exe {python3 python} args {%S %F}
         scriptExt .py errPatterns {{%F:([0-9]+):([0-9]+):}} warnRe {: aviso:} errRe {: erro:}}
    }
    formatters {
        {name yamlfmt label yamlfmt exe {yamlfmt} args {%C %F} output inplace
         config {.yamlfmt .yamlfmt.yaml .yamlfmt.yml yamlfmt.yaml yamlfmt.yml} configArg {-conf %P}}
        {name prettier label prettier exe {prettier} args {--parser yaml %F} output stdout}
    }
}
# tclint-enable line-length

# Script do verificador PyYAML: todos os documentos do arquivo, tags
# desconhecidas aceitas (!Ref do CloudFormation etc.), chaves repetidas.
dict set qc::L(yaml) linters [lmap t [qc::lget linters yaml] {
    if {[dict get $t name] eq "pyyaml"} {
        dict set t script {import sys
f = sys.argv[1]
try:
    import yaml
except ImportError:
    print(f"{f}:1:1: aviso: PyYAML não instalado (pip install pyyaml): sem verificação")
    sys.exit(0)

class L(yaml.SafeLoader):
    pass

def mapping(loader, node, deep=False):
    loader.flatten_mapping(node)
    seen = {}
    for k, _ in node.value:
        try:
            key = loader.construct_object(k, deep=True)
            hash(key)
        except Exception:
            continue
        line = k.start_mark.line + 1
        if key in seen:
            print(f"{f}:{line}:{k.start_mark.column + 1}: aviso: chave repetida "
                  f"{key!r} (a anterior está na linha {seen[key]})")
        else:
            seen[key] = line
    return yaml.SafeLoader.construct_mapping(loader, node, deep)

def any_tag(loader, suffix, node):
    if isinstance(node, yaml.MappingNode):
        return loader.construct_mapping(node)
    if isinstance(node, yaml.SequenceNode):
        return loader.construct_sequence(node)
    return loader.construct_scalar(node)

L.add_constructor(yaml.resolver.BaseResolver.DEFAULT_MAPPING_TAG, mapping)
L.add_multi_constructor("!", any_tag)
L.add_multi_constructor("tag:", any_tag)
try:
    with open(f, encoding="utf-8") as fh:
        for _ in yaml.load_all(fh, Loader=L):
            pass
except yaml.MarkedYAMLError as e:
    m = e.problem_mark or e.context_mark
    msg = e.problem or "erro"
    if e.context:
        msg += f" ({e.context})"
    print(f"{f}:{m.line + 1}:{m.column + 1}: erro: {msg}")
    sys.exit(1)
except yaml.YAMLError as e:
    print(f"{f}:1:1: erro: {e}")
    sys.exit(1)
}
    }
    set t
}]

namespace eval qc::lang::yaml {}

# Indentação (em espaços) e o resto da linha; -1 se a indentação tem tab.
proc qc::lang::yaml::splitIndent {line} {
    regexp {^([ \t]*)(.*)$} $line -> ws rest
    if {[string first \t $ws] >= 0} {return [list -1 $rest]}
    return [list [string length $ws] $rest]
}

# Linha que abre um bloco literal/dobrado (| ou >, com indicadores).
proc qc::lang::yaml::blockHeader {rest} {
    return [regexp {(?:^|[ \t:])[|>][-+0-9]*[ \t]*(?:#.*)?$} $rest]
}

# Nome da chave de uma linha "chave: ..." (sem "- " na frente), ou "".
proc qc::lang::yaml::keyOf {rest} {
    if {[regexp {^("(?:[^"\\]|\\.)*"|'(?:[^']|'')*'|[^-?:,\[\]\{\}#&*!|>'"%@` \t](?:[^:#]*[^:# \t])?)[ \t]*:(?:[ \t]|$)} $rest -> k]} {
        return $k
    }
    return ""
}

# Reindentação. Pilha de níveis {indentação original, nova}; "- " abre um
# nível na coluna do conteúdo do item. Linhas de bloco | e > mantêm a
# posição relativa à linha que abriu o bloco.
proc qc::lang::yaml::reformat {text} {
    set w [::qc::lget indent yaml]
    set lines [split [string trimright $text \n] \n]
    set out {}
    set stack {}
    set block "" ;# {indentação original da linha que abriu, deslocamento}
    set n 0
    foreach line $lines {
        incr n
        if {$block ne ""} {
            lassign $block bo delta
            lassign [splitIndent $line] ind rest
            if {[string trim $line] eq ""} {
                lappend out ""
                continue
            }
            if {$ind > $bo} {
                lappend out [string repeat " " [expr {$ind + $delta}]][string trimright $rest]
                continue
            }
            set block ""
        }
        set t [string trim $line]
        if {$t eq ""} {
            lappend out ""
            continue
        }
        lassign [splitIndent $line] ind rest
        if {$ind < 0} {error "linha $n: tab na indentação (YAML só aceita espaços)"}
        set rest [string trimright $rest]
        # marcadores de documento e diretivas: recomeça
        if {$ind == 0 && [regexp {^(?:---|\.\.\.)(?:[ \t]|$)|^%} $rest]} {
            set stack {}
            lappend out $rest
            continue
        }
        if {[string index $rest 0] eq "#"} {
            # comentário: nível existente mais próximo
            set ni 0
            foreach e $stack {
                lassign $e o nw
                if {$o <= $ind} {set ni [expr {$o == $ind ? $nw : $nw + $w}]}
            }
            lappend out [string repeat " " $ni]$rest
            continue
        }
        while {[llength $stack] && [lindex $stack end 0] > $ind} {
            set stack [lrange $stack 0 end-1]
        }
        if {[llength $stack] && [lindex $stack end 0] == $ind} {
            set ni [lindex $stack end 1]
        } else {
            set ni [expr {[llength $stack] ? [lindex $stack end 1] + $w : 0}]
            lappend stack [list $ind $ni]
        }
        # itens de lista ("-   x" vira "- x"; "- - x" aninhado)
        set o $ind
        set nw $ni
        set body ""
        while {[regexp {^-([ \t]+)(.*)$} $rest -> sp r2] && $r2 ne ""} {
            set o [expr {$o + 1 + [string length $sp]}]
            set nw [expr {$nw + 2}]
            append body "- "
            lappend stack [list $o $nw]
            set rest $r2
        }
        append body $rest
        lappend out [string repeat " " $ni]$body
        if {[blockHeader $rest] || ([string index $rest 0] in {| >} && [blockHeader " $rest"])} {
            set block [list $ind [expr {$ni - $ind}]]
        }
    }
    return [join $out \n]\n
}

# Verificador embutido (sem yamllint/Python): tab na indentação, chaves
# repetidas no mesmo mapa.
proc qc::lang::yaml::lint {text} {
    set probs {}
    set maps {} ;# pilha {indentação chaves}
    set block -1
    set n 0
    foreach line [split $text \n] {
        incr n
        lassign [splitIndent $line] ind rest
        if {[string trim $line] eq ""} {continue}
        if {$block >= 0} {
            if {$ind < 0 || $ind > $block} {continue}
            set block -1
        }
        if {$ind < 0} {
            lappend probs [list $n 1 "tab na indentação (YAML só aceita espaços)"]
            continue
        }
        if {[string index $rest 0] eq "#"} {continue}
        if {$ind == 0 && [regexp {^(?:---|\.\.\.)(?:[ \t]|$)} $rest]} {
            set maps {}
            continue
        }
        # "- chave: v" abre um mapa novo na coluna do conteúdo
        set col $ind
        set item 0
        while {[regexp {^-([ \t]+)(.*)$} $rest -> sp r2]} {
            set col [expr {$col + 1 + [string length $sp]}]
            set rest $r2
            set item 1
        }
        while {[llength $maps] && ([lindex $maps end 0] > $col
                || ($item && [lindex $maps end 0] == $col))} {
            set maps [lrange $maps 0 end-1]
        }
        set k [keyOf $rest]
        if {$k ne ""} {
            if {![llength $maps] || [lindex $maps end 0] != $col} {
                lappend maps [list $col {}]
            }
            set d [lindex $maps end 1]
            if {[dict exists $d $k]} {
                lappend probs [list $n [expr {$col + 1}] \
                    "chave repetida $k (a anterior está na linha [dict get $d $k])" 1]
            }
            dict set d $k $n
            lset maps end 1 $d
        }
        if {[blockHeader $rest]} {set block $ind}
    }
    return $probs
}

proc qc::lang::yaml::run {selOnly} {
    ::qc::lint
}
