# Groovy/Grails em projetos Gradle -- membros no autocompletar: depois de
# "x." (variável, campo, parâmetro, chamada encadeada, literal) ou
# "Classe." (estáticos), os campos, propriedades e métodos do tipo, com os
# herdados e os do GDK (each, collect, findAll...: DefaultGroovyMethods e
# os módulos de extensão dos jars). Usa o índice de lang/groovy-gradle.tcl.
#
# Sem servidor de linguagem e sem JVM: os .class são lidos direto dos jars
# (zip + zlib) e a biblioteca do Java vem de um jar que o init script grava
# no cache. As classes do projeto são lidas dos fontes (.groovy/.java), com
# o texto das abas abertas. O tipo de "x" sai da declaração mais próxima
# antes do cursor ("Tipo x", "def x = new Tipo()", "def x = expr"), dos
# campos da classe, das convenções do Grails (fooService -> FooService,
# params, session... nos controllers) e dos tipos de retorno, com
# genéricos simples (List<Livro>.get(0) -> Livro).

namespace eval qc::jvm {
    variable Z ;# Z(<jar>) = dict entrada -> {método tamanho offset}
    array set Z {}
    variable CI ;# CI(<raiz>,<fqn>) = classe lida de um jar ("" = não achada)
    array set CI {}
    variable MC ;# MC(<raiz>,<tipo>) = membros (só de classes de jars)
    array set MC {}
    variable GDK ;# GDK(<raiz>) / GDK(<raiz>,s) = dict tipo -> métodos do GDK
    array set GDK {}
    variable SC ;# SC(<arquivo>) = {chave info}: classe lida de um fonte
    array set SC {}
    variable prims {boolean byte char short int long float double void}
    variable boxes {
        boolean java.lang.Boolean byte java.lang.Byte char java.lang.Character
        short java.lang.Short int java.lang.Integer long java.lang.Long
        float java.lang.Float double java.lang.Double
    }
    variable gdkCore {
        org.codehaus.groovy.runtime.DefaultGroovyMethods
        org.codehaus.groovy.runtime.StringGroovyMethods
        org.codehaus.groovy.runtime.IOGroovyMethods
        org.codehaus.groovy.runtime.ResourceGroovyMethods
        org.codehaus.groovy.runtime.EncodingGroovyMethods
        org.codehaus.groovy.runtime.ProcessGroovyMethods
        org.codehaus.groovy.runtime.SocketGroovyMethods
        org.codehaus.groovy.vmplugin.v8.PluginDefaultGroovyMethods
        org.codehaus.groovy.vmplugin.v9.PluginDefaultGroovyMethods
        org.codehaus.groovy.vmplugin.v10.PluginDefaultGroovyMethods
    }
    variable gdkStatic {org.codehaus.groovy.runtime.DefaultGroovyStaticMethods}
    # palavras que não são tipo na frente de um nome
    variable notType {
        return new throw else case in instanceof as assert import package class interface
        trait enum record extends implements yield goto def var val final static public
        private protected abstract synchronized transient volatile native default
    }
    # variáveis implícitas do Grails (controllers, views, taglibs)
    variable implicit {
        params {grails.web.servlet.mvc.GrailsParameterMap}
        request {jakarta.servlet.http.HttpServletRequest javax.servlet.http.HttpServletRequest}
        response {jakarta.servlet.http.HttpServletResponse javax.servlet.http.HttpServletResponse}
        session {jakarta.servlet.http.HttpSession javax.servlet.http.HttpSession}
        servletContext {jakarta.servlet.ServletContext javax.servlet.ServletContext}
        flash {grails.web.mvc.FlashScope}
        grailsApplication {grails.core.GrailsApplication}
        log {org.slf4j.Logger}
    }
}

proc qc::jvm::reset {root} {
    variable CI
    variable MC
    variable GDK
    foreach a {CI MC GDK} {
        foreach k [array names $a] {
            if {[string first "$root," "$k,"] == 0} {unset ${a}($k)}
        }
    }
}

# --- jars ---------------------------------------------------------------------

# Diretório central do zip: dict nome -> {método tamanho offset}.
proc qc::jvm::zipIndex {path} {
    variable Z
    if {[info exists Z($path)]} {return $Z($path)}
    set Z($path) [dict create]
    set f [open $path rb]
    try {
        set size [file size $path]
        set n [expr {min($size, 65557)}]
        seek $f [expr {$size - $n}]
        set tail [read $f $n]
        set i [string last "PK\x05\x06" $tail]
        if {$i < 0} {return $Z($path)}
        binary scan $tail @[expr {$i + 10}]suiuiu cnt cdsize cdoff
        seek $f $cdoff
        set cd [read $f $cdsize]
    } finally {
        close $f
    }
    set d [dict create]
    set p 0
    for {set k 0} {$k < $cnt} {incr k} {
        if {[binary scan $cd @${p}iu sig] != 1 || $sig != 0x02014b50} {break}
        binary scan $cd @[expr {$p + 10}]su meth
        binary scan $cd @[expr {$p + 20}]iu csize
        binary scan $cd @[expr {$p + 28}]sususu nl el cl
        binary scan $cd @[expr {$p + 42}]iu off
        dict set d [string range $cd $p+46 [expr {$p + 45 + $nl}]] [list $meth $csize $off]
        set p [expr {$p + 46 + $nl + $el + $cl}]
    }
    return [set Z($path) $d]
}

proc qc::jvm::zipRead {path name} {
    set d [zipIndex $path]
    if {![dict exists $d $name]} {error "$name não está em $path"}
    lassign [dict get $d $name] meth csize off
    set f [open $path rb]
    try {
        seek $f $off
        binary scan [read $f 30] @26susu nl el
        seek $f [expr {$off + 30 + $nl + $el}]
        set data [read $f $csize]
    } finally {
        close $f
    }
    # tclint-disable-next-line command-args
    if {$meth == 8} {return [zlib inflate $data]}
    return $data
}

# --- .class -------------------------------------------------------------------

# dict name acc super ifaces sig fields methods; campos e métodos são
# {nome descritor assinatura acesso nomes-dos-parâmetros obsoleto}.
proc qc::jvm::parseClass {data} {
    if {[binary scan $data IuSuSuSu magic mi ma n] != 4 || $magic != 0xCAFEBABE} {
        error "classe inválida"
    }
    set p 10
    for {set i 1} {$i < $n} {incr i} {
        binary scan $data @${p}cu tag
        incr p
        switch -- $tag {
            1 {
                binary scan $data @${p}Su len
                set U($i) [encoding convertfrom utf-8 [string range $data $p+2 [expr {$p + 1 + $len}]]]
                incr p [expr {2 + $len}]
            }
            7 {binary scan $data @${p}Su R($i); incr p 2}
            8 - 16 - 19 - 20 {incr p 2}
            3 - 4 - 9 - 10 - 11 - 12 - 17 - 18 {incr p 4}
            5 - 6 {incr p 8; incr i}
            15 {incr p 3}
            default {error "constant pool: $tag"}
        }
    }
    binary scan $data @${p}SuSuSuSu acc this super nif
    incr p 8
    set ifs {}
    for {set k 0} {$k < $nif} {incr k} {
        binary scan $data @${p}Su x
        lappend ifs [string map {/ .} $U($R($x))]
        incr p 2
    }
    set fields {}
    set methods {}
    foreach what {fields methods} {
        binary scan $data @${p}Su cnt
        incr p 2
        for {set k 0} {$k < $cnt} {incr k} {
            binary scan $data @${p}SuSuSuSu macc mn md ac
            incr p 8
            set sig ""
            set pnames {}
            set dep 0
            for {set a 0} {$a < $ac} {incr a} {
                binary scan $data @${p}SuIu an alen
                incr p 6
                switch -- $U($an) {
                    Signature {binary scan $data @${p}Su si; set sig $U($si)}
                    Deprecated {set dep 1}
                    MethodParameters {
                        binary scan $data @${p}cu pc
                        for {set q 0} {$q < $pc} {incr q} {
                            binary scan $data @[expr {$p + 1 + 4 * $q}]Su pn
                            lappend pnames [expr {$pn && [info exists U($pn)] ? $U($pn) : ""}]
                        }
                    }
                }
                incr p $alen
            }
            lappend $what [list $U($mn) $U($md) $sig $macc $pnames $dep]
        }
    }
    binary scan $data @${p}Su ac
    incr p 2
    set csig ""
    for {set a 0} {$a < $ac} {incr a} {
        binary scan $data @${p}SuIu an alen
        incr p 6
        if {$U($an) eq "Signature"} {binary scan $data @${p}Su si; set csig $U($si)}
        incr p $alen
    }
    return [dict create name [string map {/ .} $U($R($this))] acc $acc \
        super [expr {$super ? [string map {/ .} $U($R($super))] : ""}] \
        ifaces $ifs sig $csig fields $fields methods $methods]
}

# --- assinaturas e tipos --------------------------------------------------------
# Tipos: {C fqn args} classe (aninhadas com $), {T nome} variável de tipo,
# {A elem} array, {P nome} primitivo, {U nome} não resolvido (só exibição),
# {S fqn} a própria classe (acesso estático; só na avaliação).

proc qc::jvm::sigType {s iv} {
    upvar 1 $iv i
    set c [string index $s $i]
    incr i
    switch -- $c {
        B {return {P byte}}
        C {return {P char}}
        D {return {P double}}
        F {return {P float}}
        I {return {P int}}
        J {return {P long}}
        S {return {P short}}
        Z {return {P boolean}}
        V {return {P void}}
        T {
            set j [string first ";" $s $i]
            if {$j < 0} {error "assinatura inválida: $s"}
            set n [string range $s $i $j-1]
            set i [expr {$j + 1}]
            return [list T $n]
        }
        L {
            set name ""
            set args {}
            while 1 {
                regexp -start $i {[^;<.]*} $s m
                append name $m
                incr i [string length $m]
                set c [string index $s $i]
                incr i
                if {$c eq ";"} {break}
                if {$c eq "<"} {
                    set args {}
                    while {[string index $s $i] ne ">"} {
                        if {$i >= [string length $s]} {error "assinatura inválida: $s"}
                        lappend args [sigArg $s i]
                    }
                    incr i
                } elseif {$c eq "."} {
                    append name "\$"
                } else {
                    error "assinatura inválida: $s"
                }
            }
            return [list C [string map {/ .} $name] $args]
        }
        default {
            if {$c eq "\["} {return [list A [sigType $s i]]}
            error "assinatura inválida: $s"
        }
    }
}

proc qc::jvm::sigArg {s iv} {
    upvar 1 $iv i
    switch -- [string index $s $i] {
        * {incr i; return {C java.lang.Object {}}}
        + {incr i; return [sigType $s i]}
        - {incr i; sigType $s i; return {C java.lang.Object {}}}
    }
    return [sigType $s i]
}

# <T:limite;U::limite> -> dict nome -> limite
proc qc::jvm::sigTParams {s iv} {
    upvar 1 $iv i
    incr i
    set out [dict create]
    while {[string index $s $i] ne ">"} {
        set j [string first : $s $i]
        if {$j < 0} {error "assinatura inválida: $s"}
        set n [string range $s $i $j-1]
        set i $j
        set bound {C java.lang.Object {}}
        set first 1
        while {[string index $s $i] eq ":"} {
            incr i
            if {[string index $s $i] eq ":"} {continue}
            set b [sigType $s i]
            if {$first} {set bound $b}
            set first 0
        }
        dict set out $n $bound
    }
    incr i
    return $out
}

# {parâmetros-de-tipo {tipos dos parâmetros} retorno}
proc qc::jvm::sigMethod {s} {
    set i 0
    set tps {}
    if {[string index $s 0] eq "<"} {set tps [sigTParams $s i]}
    incr i
    set ps {}
    while {[string index $s $i] ne ")"} {
        if {$i >= [string length $s]} {error "assinatura inválida: $s"}
        lappend ps [sigType $s i]
    }
    incr i
    return [list $tps $ps [sigType $s i]]
}

# Troca variáveis de tipo pelo que bind diz; keep=0 apaga as que sobram
# (viram Object).
proc qc::jvm::subst {t bind {keep 1}} {
    switch -- [lindex $t 0] {
        T {
            set n [lindex $t 1]
            if {[dict exists $bind $n]} {return [dict get $bind $n]}
            return [expr {$keep ? $t : {C java.lang.Object {}}}]
        }
        A {return [list A [subst [lindex $t 1] $bind $keep]]}
        C {
            set a [lindex $t 2]
            if {![llength $a]} {return $t}
            return [list C [lindex $t 1] [lmap x $a {subst $x $bind $keep}]]
        }
    }
    return $t
}

proc qc::jvm::tdisp {t} {
    switch -- [lindex $t 0] {
        C - S {
            set s [string map {$ .} [regsub {^.*\.} [lindex $t 1] {}]]
            if {[llength [lindex $t 2]]} {
                append s <[join [lmap a [lindex $t 2] {tdisp $a}] {, }]>
            }
            return $s
        }
        T - P - U {return [lindex $t 1]}
        A {return "[tdisp [lindex $t 1]]\[\]"}
    }
    return ?
}

# Tipo usado para procurar membros: sem variáveis soltas, primitivos
# viram a classe correspondente; void e desconhecidos viram {}.
proc qc::jvm::concrete {t} {
    variable boxes
    set t [subst $t {} 0]
    switch -- [lindex $t 0] {
        P {
            set n [lindex $t 1]
            if {[dict exists $boxes $n]} {return [list C [dict get $boxes $n] {}]}
            return {}
        }
        C - A - S {return $t}
    }
    return {}
}

# --- classes --------------------------------------------------------------------

# Jar com a classe fqn (as aninhadas ficam no jar da de fora); hint é o jar
# da subclasse, para superclasses não públicas.
proc qc::jvm::jarFor {root fqn {hint ""}} {
    upvar #0 ::qc::gradle::G G
    set outer [regsub {\$.*$} $fqn {}]
    if {[info exists G($root,where)] && [dict exists $G($root,where) $outer]} {
        set j [dict get $G($root,where) $outer]
        if {$j < 0} {return $G($root,jdk)}
        return [lindex $G($root,jars) $j]
    }
    if {[regexp {^(?:java|javax|org\.w3c|org\.xml)\.} $fqn] && [info exists G($root,jdk)]} {
        if {$G($root,jdk) ne ""} {return $G($root,jdk)}
    }
    return $hint
}

# dict tparams super ifaces iface members jar src; membros são
# {nome field|method estático {{tipo nome} ...} retorno obsoleto}.
proc qc::jvm::classInfo {root fqn {hint ""}} {
    variable CI
    set src [::qc::gradle::srcFile $root $fqn]
    if {$src ne ""} {
        if {[catch {srcInfo $root $src $fqn} ci]} {return ""}
        return $ci
    }
    set k $root,$fqn
    if {[info exists CI($k)]} {return $CI($k)}
    set CI($k) ""
    set jar [jarFor $root $fqn $hint]
    if {$jar eq "" || [catch {zipRead $jar [string map {. /} $fqn].class} data]} {
        return ""
    }
    if {[catch {jarInfo [parseClass $data] $jar} ci]} {return ""}
    return [set CI($k) $ci]
}

proc qc::jvm::jarInfo {pc jar} {
    set tps {}
    set sup {}
    set ifs {}
    set csig [dict get $pc sig]
    if {$csig eq "" || [catch {
        set i 0
        if {[string index $csig 0] eq "<"} {set tps [sigTParams $csig i]}
        set sup [sigType $csig i]
        while {$i < [string length $csig]} {lappend ifs [sigType $csig i]}
    }]} {
        set tps {}
        set sup [expr {[dict get $pc super] ne "" ? [list C [dict get $pc super] {}] : {}}]
        set ifs [lmap x [dict get $pc ifaces] {list C $x {}}]
    }
    set mems {}
    foreach f [dict get $pc fields] {
        lassign $f n d s acc - dep
        if {!($acc & 0x0001) || ($acc & 0x1000) || [string match {*$*} $n]} {continue}
        set i 0
        if {$s eq "" || [catch {sigType $s i} t]} {
            set i 0
            if {[catch {sigType $d i} t]} {continue}
        }
        lappend mems [list $n field [expr {($acc & 0x0008) != 0}] {} $t $dep]
    }
    foreach m [dict get $pc methods] {
        lassign $m n d s acc pn dep
        if {!($acc & 0x0001) || ($acc & 0x1040) || [regexp {^<|\$} $n]} {continue}
        if {$s eq "" || [catch {sigMethod $s} r]} {
            if {[catch {sigMethod $d} r]} {continue}
        }
        lassign $r - params ret
        set ps {}
        set k 0
        foreach t $params {
            lappend ps [list $t [lindex $pn $k]]
            incr k
        }
        lappend mems [list $n method [expr {($acc & 0x0008) != 0}] $ps $ret $dep]
    }
    return [dict create tparams $tps super $sup ifaces $ifs \
        iface [expr {([dict get $pc acc] & 0x0200) != 0}] members $mems jar $jar src ""]
}

proc qc::jvm::known {root fqn} {
    upvar #0 ::qc::gradle::G G
    if {[info exists G($root,where)] && [dict exists $G($root,where) $fqn]} {return 1}
    return [expr {[::qc::gradle::srcFile $root $fqn] ne ""}]
}

# Nome de tipo como aparece no código -> fqn ("" se não achar), pelos
# imports imp do arquivo ({pacote explícitos curingas}).
proc qc::jvm::resolveName {root imp name} {
    lassign $imp pkg exp wild
    if {[string first . $name] >= 0} {
        if {[known $root $name]} {return $name}
        # Externa.Interna (Map.Entry), também com o pacote na frente
        set parts [split $name .]
        for {set k [expr {[llength $parts] - 1}]} {$k >= 1} {incr k -1} {
            set h [resolveName $root $imp [join [lrange $parts 0 $k-1] .]]
            if {$h eq ""} {continue}
            set f "$h\$[join [lrange $parts $k end] \$]"
            if {[classInfo $root $f] ne ""} {return $f}
        }
        return ""
    }
    if {[dict exists $exp $name]} {return [dict get $exp $name]}
    foreach p [list $pkg {*}$wild java.lang java.util java.io java.net groovy.lang groovy.util] {
        set f [expr {$p eq "" ? $name : "$p.$name"}]
        if {[known $root $f]} {return $f}
    }
    if {$name in {BigDecimal BigInteger}} {return java.math.$name}
    return ""
}

# Divide nas vírgulas de fora de <>, (), [] e {}.
proc qc::jvm::splitTop {s} {
    set out {}
    set cur ""
    set d 0
    foreach c [split $s ""] {
        if {$c in {< ( \[ \{}} {
            incr d
        } elseif {$c in {> ) \] \}}} {
            incr d -1
        } elseif {$c eq "," && $d == 0} {
            lappend out $cur
            set cur ""
            continue
        }
        append cur $c
    }
    if {[string trim $cur] ne "" || [llength $out]} {lappend out $cur}
    return $out
}

# "Map<String, List<Livro>>[]" -> tipo
proc qc::jvm::parseTypeStr {root imp s} {
    variable prims
    set s [string trim $s]
    set dims 0
    while {[regexp {^(.*)\[\]$} $s -> s]} {
        incr dims
        set s [string trim $s]
    }
    if {![regexp {^([[:alnum:]_$.]+)\s*(?:<(.*)>)?$} $s -> name args]} {return {}}
    if {$name in $prims} {
        set t [list P $name]
    } elseif {$name in {def var val}} {
        set t {C java.lang.Object {}}
    } else {
        set fqn [resolveName $root $imp $name]
        if {$fqn eq ""} {
            set t [list U [regsub {^.*\.} $name {}]]
        } else {
            set as {}
            foreach a [splitTop $args] {
                set a [string trim $a]
                if {$a eq "?" || [string match {\? super *} $a]} {
                    lappend as {C java.lang.Object {}}
                } elseif {[regexp {^\?\s+extends\s+(.*)$} $a -> b]} {
                    lappend as [parseTypeStr $root $imp $b]
                } else {
                    lappend as [parseTypeStr $root $imp $a]
                }
            }
            set t [list C $fqn $as]
        }
    }
    for {set k 0} {$k < $dims} {incr k} {set t [list A $t]}
    return $t
}

# --- classes do projeto (fontes) -----------------------------------------------

# Texto sem comentários; strings viram "" (as quebras de linha ficam).
proc qc::jvm::stripCode {text} {
    # tclint-disable-next-line line-length
    set re {/\*(?:[^*]|\*(?!/))*(?:\*/)?|//[^\n]*|"""(?:[^"\\]|\\.|"(?!""))*(?:""")?|'''(?:[^'\\]|\\.|'(?!''))*(?:''')?|"(?:[^"\\\n]|\\.)*"?|'(?:[^'\\\n]|\\.)*'?}
    set out ""
    set last 0
    foreach r [regexp -all -indices -inline -- $re $text] {
        lassign $r a b
        append out [string range $text $last $a-1]
        set s [string range $text $a $b]
        set nl [string repeat \n [regexp -all \n $s]]
        if {[string index $s 0] in {\" '}} {append out "\"\"$nl"} else {append out " $nl"}
        set last [expr {$b + 1}]
    }
    return $out[string range $text $last end]
}

proc qc::jvm::srcText {path} {
    foreach w $::qc::tabs {
        if {[info exists ::qc::TB($w,file)] && $::qc::TB($w,file) eq $path} {
            return [$w get 1.0 end-1c]
        }
    }
    return [::qc::readFile $path]
}

# Campos e métodos da classe fqn declarada em path (só o nível do corpo da
# classe; os tipos resolvidos pelos imports do arquivo).
proc qc::jvm::srcInfo {root path fqn} {
    variable SC
    upvar #0 ::qc::gradle::G G
    set text [srcText $path]
    # tclint-disable-next-line command-args
    set key [list [zlib crc32 [encoding convertto utf-8 $text]] $fqn \
        [expr {[info exists G($root,where)] ? [dict size $G($root,where)] : 0}]]
    if {[info exists SC($path)] && [lindex $SC($path) 0] eq $key} {return [lindex $SC($path) 1]}
    set code [stripCode $text]
    set imp [::qc::gradle::fileImports $text]
    set short [regsub {^.*[.$]} $fqn {}]
    set re "\\m(class|interface|trait|enum|record)\\s+[::qc::reQuote $short]\\M"
    if {![regexp -indices -- $re $code m kw]} {error "classe $short não achada em $path"}
    set kind [string range $code {*}$kw]
    set ob [string first "\{" $code [lindex $m 1]]
    if {$ob < 0} {error "classe sem corpo"}
    set header [string range $code [lindex $m 1]+1 $ob-1]
    set tps [dict create]
    if {[regexp {^\s*<(.*?)>} $header -> tp]} {
        foreach x [splitTop $tp] {
            if {[regexp {^\s*([[:alnum:]_]+)} $x -> n]} {dict set tps $n {C java.lang.Object {}}}
        }
    }
    set sup {}
    set ifs {}
    if {[regexp {\mextends\s+(.*?)(?:\mimplements\M|$)} $header -> ext]} {
        set lst [lmap x [splitTop $ext] {parseTypeStr $root $imp $x}]
        if {$kind in {interface trait}} {set ifs $lst} else {set sup [lindex $lst 0]}
    }
    if {[regexp {\mimplements\s+(.*)$} $header -> impl]} {
        foreach x [splitTop $impl] {lappend ifs [parseTypeStr $root $imp $x]}
    }
    if {$sup eq "" && $kind eq "enum"} {set sup [list C java.lang.Enum [list [list C $fqn {}]]]}
    # Grails: interfaces implícitas do artefato (GormEntity, Controller...)
    set art [::qc::grails::artefact $path [string range $code 0 [lindex $m 0]]]
    lappend ifs {*}[::qc::grails::implicitIfaces $root $art $fqn]
    if {$sup eq ""} {set sup {C java.lang.Object {}}}
    # linhas no nível 1 (corpo da classe)
    set mods {(?:(?:public|protected|private|static|final|abstract|synchronized|native|default|transient|volatile)\s+)*}
    set type {[[:alpha:]_][[:alnum:]_.]*(?:<[^()=;{}]*>)?(?:\[\])*}
    set mems {}
    set depth 1
    foreach line [split [string range $code $ob+1 end] \n] {
        if {$depth == 1} {
            set l [regsub -all {@[[:alnum:]_.]+(?:\([^)]*\))?\s*} $line ""]
            regexp "^\\s*($mods)(.*)$" $l -> md rest
            set st [regexp {\mstatic\M} $md]
            set priv [regexp {\mprivate\M} $md]
            if {[regexp "^($type)\\s+(\[\[:alpha:\]_\]\[\[:alnum:\]_\]*)\\s*\\((.*)" $rest -> rt n ptxt]
                || ([regexp "^()(\[\[:alpha:\]_\]\[\[:alnum:\]_\]*)\\s*\\((.*)" $rest -> rt n ptxt]
                    && $md ne "" && $n ne $short)} {
                if {!$priv && $n ne $short && $rt ni {new return else}} {
                    set ret [expr {$rt in {"" def} ? {C java.lang.Object {}} : [parseTypeStr $root $imp $rt]}]
                    set ps {}
                    set ptxt [string range $ptxt 0 [expr {[string first ) $ptxt] - 1}]]
                    foreach pa [splitTop $ptxt] {
                        set pa [string trim [regsub {=.*$} [regsub {^\s*final\s+} $pa ""] ""]]
                        if {[regexp {^(.*\S)\s+([[:alnum:]_]+)$} $pa -> pt pn]} {
                            lappend ps [list [parseTypeStr $root $imp $pt] $pn]
                        } elseif {$pa ne ""} {
                            lappend ps [list {C java.lang.Object {}} $pa]
                        }
                    }
                    lappend mems [list $n method $st $ps $ret 0]
                }
            } elseif {[regexp "^($type)\\s+(\[\[:alpha:\]_\]\[\[:alnum:\]_\]*)\\s*(?:=(.*)|;|$)" $rest -> ft n init]
                || ([regexp "^()(\[\[:alpha:\]_\]\[\[:alnum:\]_\]*)\\s*(?:=(.*)|;|$)" $rest -> ft n init]
                    && $md ne "")} {
                if {!$priv && $ft ni {return new throw else}} {
                    if {$ft in {"" def var}} {
                        set t {C java.lang.Object {}}
                        if {[regexp "^\\s*new\\s+($type)" $init -> nt]} {set t [parseTypeStr $root $imp $nt]}
                    } else {
                        set t [parseTypeStr $root $imp $ft]
                    }
                    lappend mems [list $n field $st {} $t 0]
                }
            }
        }
        incr depth [expr {[regexp -all {\{} $line] - [regexp -all {\}} $line]}]
        if {$depth <= 0} {break}
    }
    if {$art eq "domain"} {
        set mems [lmap x $mems {
            if {[lindex $x 2] && [lindex $x 0] in $::qc::grails::config} {continue}
            set x
        }]
        lappend mems {*}[::qc::grails::domainExtras $root $code $imp $mems]
    }
    set ci [dict create tparams $tps super $sup ifaces $ifs \
        iface [expr {$kind in {interface trait}}] members $mems jar "" src $path \
        domain [expr {$art eq "domain"}] artefact $art]
    set SC($path) [list $key $ci]
    return $ci
}

# --- membros ------------------------------------------------------------------

# Métodos do GDK e dos módulos de extensão: dict tipo do 1º parâmetro ->
# métodos (sem esse parâmetro).
proc qc::jvm::gdk {root} {
    variable GDK
    variable gdkCore
    variable gdkStatic
    upvar #0 ::qc::gradle::G G
    if {[info exists GDK($root)]} {return}
    set GDK($root) [dict create]
    set GDK($root,s) [dict create]
    set lst {}
    foreach c $gdkCore {lappend lst i $c}
    foreach c $gdkStatic {lappend lst s $c}
    if {[info exists G($root,ext)]} {lappend lst {*}$G($root,ext)}
    foreach {t c} $lst {
        set ci [classInfo $root $c]
        if {$ci eq ""} {continue}
        set slot [expr {$t eq "s" ? "$root,s" : $root}]
        foreach m [dict get $ci members] {
            lassign $m n kind st ps ret dep
            if {$kind ne "method" || !$st || $dep || ![llength $ps]} {continue}
            set key [selfKey [lindex $ps 0 0]]
            if {$key eq ""} {continue}
            dict lappend GDK($slot) $key [list $n method [expr {$t eq "s"}] [lrange $ps 1 end] $ret $c]
        }
    }
}

proc qc::jvm::selfKey {t} {
    variable boxes
    switch -- [lindex $t 0] {
        C {return [lindex $t 1]}
        T {return java.lang.Object}
        P {
            set n [lindex $t 1]
            return [expr {[dict exists $boxes $n] ? [dict get $boxes $n] : ""}]
        }
        A {
            set e [lindex $t 1]
            switch -- [lindex $e 0] {
                C {return "[lindex $e 1]\[\]"}
                P {return "[lindex $e 1]\[\]"}
                T {return "java.lang.Object\[\]"}
            }
        }
    }
    return ""
}

proc qc::jvm::walk {root t st hint depth} {
    upvar 1 out out gd gd seen seen vis vis cache cache
    variable GDK
    if {$depth > 25 || [lindex $t 0] ne "C"} {return}
    set fqn [lindex $t 1]
    if {[dict exists $vis $fqn]} {return}
    dict set vis $fqn 1
    set ci [classInfo $root $fqn $hint]
    if {$ci eq ""} {return}
    if {[dict get $ci src] ne ""} {set cache 0}
    set bind [dict create]
    set args [lindex $t 2]
    set tps [dict get $ci tparams]
    if {[llength $args] && [llength $args] == [dict size $tps]} {
        foreach n [dict keys $tps] a $args {dict set bind $n $a}
    }
    foreach m [dict get $ci members] {
        lassign $m n kind mst ps ret dep
        if {$st && !$mst} {continue}
        set ps [lmap p $ps {list [subst [lindex $p 0] $bind] [lindex $p 1]}]
        set key [expr {$kind eq "field" ? $n : "$n\([join [lmap p $ps {tdisp [lindex $p 0]}] ,])"}]
        if {[dict exists $seen $key]} {continue}
        dict set seen $key 1
        lappend out [list $n $kind $mst $ps [subst $ret $bind] $fqn $dep 0]
    }
    # trait (GormEntity...): os estáticos ficam em Trait$Helper, com a
    # classe como 1º parâmetro
    if {$st && [dict get $ci iface]} {
        set hc [classInfo $root "$fqn\$Trait\$Helper" [dict get $ci jar]]
        if {$hc ne ""} {
            foreach m [dict get $hc members] {
                lassign $m n kind mst ps ret dep
                if {!$mst || $kind ne "method" || ![llength $ps]
                    || [simpleName [lindex $ps 0 0]] ne "Class"} {
                    continue
                }
                set ps [lmap p [lrange $ps 1 end] {list [subst [lindex $p 0] $bind] [lindex $p 1]}]
                set key "$n\([join [lmap p $ps {tdisp [lindex $p 0]}] ,])"
                if {[dict exists $seen $key]} {continue}
                dict set seen $key 1
                lappend out [list $n method 1 $ps [subst $ret $bind] $fqn $dep 0]
            }
        }
    }
    set g [expr {$st ? $GDK($root,s) : $GDK($root)}]
    if {[dict exists $g $fqn]} {
        foreach m [dict get $g $fqn] {
            lassign $m n kind mst ps ret ext
            set key "$n\([join [lmap p $ps {tdisp [lindex $p 0]}] ,])"
            if {[dict exists $seen $key]} {continue}
            dict set seen $key 1
            lappend gd [list $n $kind $mst $ps $ret $ext 0 1 "" $fqn]
        }
    }
    set h [dict get $ci jar]
    if {[dict get $ci super] ne ""} {walk $root [subst [dict get $ci super] $bind] $st $h [expr {$depth + 1}]}
    foreach i [dict get $ci ifaces] {walk $root [subst $i $bind] $st $h [expr {$depth + 1}]}
}

# Membros do tipo t: {nome field|method|prop estático {{tipo nome}...}
# retorno declarado-em obsoleto gdk getter self}; os do GDK no fim
# (declarado-em = a classe de extensão, self = o tipo do 1º parâmetro);
# getter só nas propriedades. {S fqn} = só os
# estáticos.
proc qc::jvm::members {root t} {
    variable MC
    set key $root,$t
    if {[info exists MC($key)]} {return $MC($key)}
    gdk $root
    set out {}
    set gd {}
    set seen [dict create]
    set vis [dict create]
    set cache 1
    switch -- [lindex $t 0] {
        NS {return [::qc::grails::nsMembers $root [lindex $t 1]]}
        S {
            walk $root [list C [lindex $t 1] {}] 1 "" 0
            if {[::qc::grails::isDomain $root [lindex $t 1]]} {
                lappend out {*}[::qc::grails::finderMembers $root [lindex $t 1]]
            }
        }
        C {
            walk $root $t 0 "" 0
            walk $root {C java.lang.Object {}} 0 "" 0
        }
        A {
            lappend out [list length field 0 {} {P int} "" 0 0]
            variable GDK
            foreach k [list [selfKey $t] "java.lang.Object\[\]"] {
                if {[dict exists $GDK($root) $k]} {
                    foreach m [dict get $GDK($root) $k] {
                        lassign $m n kind mst ps ret ext
                        lappend gd [list $n $kind 0 $ps $ret $ext 0 1 "" $k]
                    }
                }
            }
            walk $root {C java.lang.Object {}} 0 "" 0
        }
        default {return {}}
    }
    # propriedades do Groovy: getX()/isX() sem parâmetros -> x
    set props {}
    foreach m $out {
        lassign $m n kind mst ps ret decl dep
        if {$kind ne "method" || [llength $ps]} {continue}
        if {[regexp {^get([A-Z].*)$} $n -> rest] || ([regexp {^is([A-Z].*)$} $n -> rest]
            && $ret eq {P boolean})} {
            if {![string is upper [string index $rest 1]]} {
                set rest [string tolower [string index $rest 0]][string range $rest 1 end]
            }
            if {[dict exists $seen $rest] || $rest in {class metaClass}} {continue}
            dict set seen $rest 1
            lappend props [list $rest prop $mst {} $ret $decl $dep 0 $n]
        }
    }
    set res [concat $out $props $gd]
    if {$cache} {set MC($key) $res}
    return $res
}

# Tipo de um membro: campo/propriedade (call=0) ou método com n argumentos.
proc qc::jvm::memberType {root t name call {n -1}} {
    set best {}
    foreach m [members $root $t] {
        lassign $m mn kind - ps ret
        if {$mn ne $name} {continue}
        if {$call} {
            if {$kind ne "method"} {continue}
            if {$n < 0 || [llength $ps] == $n} {return [concrete $ret]}
            if {$best eq ""} {set best [concrete $ret]}
        } elseif {$kind in {field prop}} {
            return [concrete $ret]
        }
    }
    if {$best eq "" && $call && [lindex $t 0] eq "S"} {
        set best [::qc::grails::finderType $root [lindex $t 1] $name]
    }
    return $best
}

# Supertipos de fqn (inclusive), para saber se é Map, Collection...
proc qc::jvm::isA {root fqn target {depth 0}} {
    if {$fqn eq $target} {return 1}
    if {$depth > 20} {return 0}
    set ci [classInfo $root $fqn]
    if {$ci eq ""} {return 0}
    foreach s [list [dict get $ci super] {*}[dict get $ci ifaces]] {
        if {[lindex $s 0] eq "C" && [isA $root [lindex $s 1] $target [expr {$depth + 1}]]} {return 1}
    }
    return 0
}

# Tipo de x[i].
proc qc::jvm::elemType {root t} {
    switch -- [lindex $t 0] {
        A {return [concrete [lindex $t 1]]}
        C {
            set fqn [lindex $t 1]
            set args [lindex $t 2]
            if {$fqn eq "java.lang.String"} {return $t}
            if {![llength $args]} {return {}}
            if {[isA $root $fqn java.util.Map]} {return [concrete [lindex $args end]]}
            return [concrete [lindex $args 0]]
        }
    }
    return {}
}

# --- avaliação de expressões ------------------------------------------------------

proc qc::jvm::matchBack {s i o c} {
    set d 0
    for {set k $i} {$k >= 0} {incr k -1} {
        set ch [string index $s $k]
        if {$ch eq $c} {
            incr d
        } elseif {$ch eq $o} {
            incr d -1
            if {$d == 0} {return $k}
        }
    }
    return -1
}

proc qc::jvm::nargs {inner} {
    if {[string trim $inner] eq ""} {return 0}
    return [llength [splitTop $inner]]
}

# Cadeia que termina no fim de s ("a.b(1)[0].c", "new Foo<X>()", "'x'"):
# {início segmentos}; segmentos {id nome} {call nome n} {index} {new tipo}
# {lit fqn} {expr texto}.
proc qc::jvm::chainParse {s} {
    set i [string length $s]
    while {$i > 0 && [string index $s $i-1] in {" " "\t"}} {incr i -1}
    set segs {}
    set extra 0 ;# closure depois da chamada: foo(a) { } / foo { }
    while {$i > 0} {
        set c [string index $s $i-1]
        if {$c eq "\}"} {
            set j [matchBack $s [expr {$i - 1}] "\{" "\}"]
            if {$j < 0} {return {}}
            set i $j
            while {$i > 0 && [string index $s $i-1] in {" " "\t"}} {incr i -1}
            set extra 1
            if {[string index $s $i-1] ne ")"} {
                if {![regexp {[[:alnum:]_$]+$} [string range $s 0 $i-1] nm]} {return {}}
                incr i -[string length $nm]
                lappend segs [list call $nm 1]
                set extra 0
                if {![link]} {break}
                continue
            }
            continue
        }
        if {$c eq ")"} {
            set j [matchBack $s [expr {$i - 1}] ( )]
            if {$j < 0} {return {}}
            set inner [string range $s $j+1 $i-2]
            set i $j
            set pre [string range $s 0 $i-1]
            if {[regexp {\mnew\s+([[:alnum:]_$.]+\s*(?:<.*>)?)\s*$} $pre m ty]} {
                lappend segs [list new $ty]
                incr i -[string length $m]
                break
            }
            regexp {[[:alnum:]_$]*$} $pre nm
            if {$nm eq ""} {
                lappend segs [list expr $inner]
            } else {
                lappend segs [list call $nm [expr {[nargs $inner] + $extra}]]
                incr i -[string length $nm]
            }
            set extra 0
        } elseif {$c eq "\]"} {
            set j [matchBack $s [expr {$i - 1}] "\[" "\]"]
            if {$j < 0} {return {}}
            set inner [string range $s $j+1 $i-2]
            set i $j
            if {$i > 0 && [regexp {[[:alnum:]_$)\]"']} [string index $s $i-1]]} {
                lappend segs {index}
                continue
            }
            set map 0
            foreach x [splitTop $inner] {
                if {[regexp {^\s*[[:alnum:]_'"]+\s*:} $x] || [string trim $x] eq ":"} {set map 1}
            }
            lappend segs [list lit [expr {$map ? "java.util.LinkedHashMap" : "java.util.ArrayList"}]]
            break
        } elseif {$c eq "\"" || $c eq "'"} {
            set j [string last $c $s [expr {$i - 2}]]
            if {$j < 0} {return {}}
            set i $j
            lappend segs {lit java.lang.String}
            break
        } elseif {[regexp {[[:alnum:]_$]} $c]} {
            regexp {[[:alnum:]_$]+$} [string range $s 0 $i-1] nm
            incr i -[string length $nm]
            if {[string is digit [string index $nm 0]]} {
                set f [expr {[regexp {[lL]$} $nm] ? "java.lang.Long" : [regexp {[gG]$} $nm]
                    ? "java.math.BigInteger" : "java.lang.Integer"}]
                if {[regexp {[0-9]\.$} [string range $s 0 $i-1]]} {set f java.math.BigDecimal}
                lappend segs [list lit $f]
                break
            }
            lappend segs [list id $nm]
        } else {
            break
        }
        if {![link]} {break}
    }
    return [list $i [lreverse $segs]]
}

# Dentro de chainParse: consome o "." (ou "?.", "*.") antes do segmento.
proc qc::jvm::link {} {
    upvar 1 s s i i
    if {$i > 0 && [string index $s $i-1] eq "."} {
        incr i -1
        if {$i > 0 && [string index $s $i-1] in {? *}} {incr i -1}
        return 1
    }
    return 0
}

# Contexto da avaliação: dict root imp pre post cur (fqn da classe do
# arquivo atual) depth.
proc qc::jvm::evalExpr {ctx s} {
    if {[dict get $ctx depth] > 4} {return {}}
    dict incr ctx depth
    set s [string trim [regsub {;\s*$} [string trim $s] ""]]
    set root [dict get $ctx root]
    set imp [dict get $ctx imp]
    if {[regexp {^(.*\S)\s+as\s+([[:alnum:]_.$]+(?:<.*>)?(?:\[\])*)$} $s -> - ty]} {
        return [concrete [parseTypeStr $root $imp $ty]]
    }
    if {[regexp {^\(\s*([A-Z][[:alnum:]_.$]*(?:<.*>)?(?:\[\])*)\s*\)\s*[^\s.]} $s -> ty]} {
        return [concrete [parseTypeStr $root $imp $ty]]
    }
    lassign [chainParse $s] start segs
    if {$start eq "" || $start != 0 || ![llength $segs]} {return {}}
    return [evalSegs $ctx $segs]
}

proc qc::jvm::evalSegs {ctx segs} {
    set root [dict get $ctx root]
    set imp [dict get $ctx imp]
    set t {}
    set pkg ""
    set first 1
    foreach seg $segs {
        lassign $seg k a b
        if {$first} {
            set first 0
            switch -- $k {
                lit {set t [list C $a {}]}
                new {set t [concrete [parseTypeStr $root $imp $a]]}
                expr {set t [evalExpr $ctx $a]}
                call {
                    set cur [dict get $ctx cur]
                    if {$cur ne ""} {set t [memberType $root [list C $cur {}] $a 1 $b]}
                }
                id {
                    if {$a eq "this"} {
                        if {[dict get $ctx cur] ne ""} {set t [list C [dict get $ctx cur] {}]}
                    } elseif {[string is upper [string index $a 0]]} {
                        set f [resolveName $root $imp $a]
                        if {$f ne ""} {set t [list S $f]}
                    } else {
                        set t [varType $ctx $a]
                        if {$t eq "" && [dict exists [::qc::grails::namespaces $root] $a]} {
                            set t [list NS $a]
                        }
                        if {$t eq ""} {set pkg $a}
                    }
                }
            }
            continue
        }
        if {$pkg ne ""} {
            # pacote.Classe
            if {$k ne "id"} {return {}}
            append pkg .$a
            if {[known $root $pkg]} {
                set t [list S $pkg]
                set pkg ""
            }
            continue
        }
        if {$t eq ""} {return {}}
        switch -- $k {
            id {
                if {[lindex $t 0] eq "S"} {
                    set nested "[lindex $t 1]\$$a"
                    if {$a eq "class"} {
                        set t [list C java.lang.Class [list [list C [lindex $t 1] {}]]]
                    } elseif {[string is upper [string index $a 0]] && [classInfo $root $nested] ne ""} {
                        set t [list S $nested]
                    } else {
                        set t [memberType $root $t $a 0]
                    }
                } else {
                    set t [memberType $root $t $a 0]
                }
            }
            call {set t [memberType $root $t $a 1 $b]}
            index {set t [elemType $root $t]}
            default {return {}}
        }
    }
    if {$pkg ne ""} {return {}}
    return $t
}

# Tipo da variável name: declaração mais próxima antes do cursor (senão a
# primeira depois: campos), convenções do Grails.
proc qc::jvm::varType {ctx name} {
    variable notType
    variable implicit
    set root [dict get $ctx root]
    set imp [dict get $ctx imp]
    set N [::qc::reQuote $name]
    # tclint-disable-next-line line-length
    set typed [string map [list @N $N] {(?:^|[^[:alnum:]_.$])([[:alpha:]_][[:alnum:]_.]*(?:<[^()=;{}\n]*>)?(?:\[\])*)[ \t]+@N[ \t]*(?:[=;,):]|->|$|\min\M)}]
    set untyped [string map [list @N $N] {\m(?:def|var|val|final)[ \t]+@N[ \t]*=[ \t]*([^\n;]+)}]
    set decl ""
    foreach where {pre post} {
        set code [dict get $ctx $where]
        set best ""
        set bpos -1
        foreach {all g} [regexp -all -indices -inline -line -- $typed $code] {
            set ty [string range $code {*}$g]
            if {$ty in $notType} {continue}
            set pos [lindex $g 0]
            if {$where eq "pre" ? $pos > $bpos : $bpos < 0} {
                set bpos $pos
                set best [list typed $ty]
            }
        }
        foreach {all g} [regexp -all -indices -inline -line -- $untyped $code] {
            set pos [lindex $all 0]
            if {$where eq "pre" ? $pos > $bpos : ($bpos < 0 || $pos < $bpos)} {
                set bpos $pos
                set best [list expr [string range $code {*}$g]]
            }
        }
        if {$best ne ""} {
            set decl $best
            break
        }
    }
    lassign $decl how what
    if {$how eq "typed"} {
        set t [concrete [parseTypeStr $root $imp $what]]
        if {$t ne ""} {return $t}
    } elseif {$how eq "expr"} {
        set t [evalExpr $ctx $what]
        if {$t ne "" && $t ne {C java.lang.Object {}}} {return $t}
    }
    # campo/propriedade da classe atual (inclusive herdados e dos traits do
    # Grails: params, session, out...)
    set cur [dict get $ctx cur]
    if {$cur ne "" && $how eq ""} {
        set t [memberType $root [list C $cur {}] $name 0]
        if {$t ne "" && $t ne {C java.lang.Object {}}} {return $t}
    }
    # Grails: variáveis implícitas e beans injetados (def livroService)
    if {[dict exists $implicit $name]} {
        foreach f [dict get $implicit $name] {
            if {[known $root $f]} {return [list C $f {}]}
        }
    }
    set cap [string toupper [string index $name 0]][string range $name 1 end]
    set f [resolveName $root $imp $cap]
    if {$f ne ""} {return [list C $f {}]}
    # bean do projeto em outro pacote (injetado pelo nome, sem import)
    set pc [::qc::gradle::srcClasses $root]
    if {[dict exists $pc $cap]} {return [list C [lindex [dict get $pc $cap] 0 0] {}]}
    if {$how eq "expr" && $t ne ""} {return $t}
    return {}
}

# --- autocompletar -------------------------------------------------------------

# Itens {rótulo palavra ""} dos membros do tipo t; own=1 sem os de Object
# e do GDK.
proc qc::jvm::items {root t {own 0}} {
    set out {}
    foreach m [members $root $t] {
        lassign $m n kind st ps ret decl dep gdkf
        if {$own && ($gdkf || $decl eq "java.lang.Object")} {continue}
        if {$kind eq "method"} {
            set pd [join [lmap p $ps {string trim "[tdisp [lindex $p 0]] [lindex $p 1]"}] ", "]
            set lbl "$n\($pd)  [tdisp $ret]"
            set w [expr {[llength $ps] ? $n : "$n\()"}]
        } else {
            set lbl "$n  [tdisp $ret]"
            set w $n
        }
        if {$dep} {append lbl "  (obsoleto)"}
        lappend out [list $lbl $w ""]
    }
    return $out
}

# Contexto para avaliar no editor atual, na posição idx.
proc qc::jvm::context {root {idx insert}} {
    set ed $::qc::ed
    set text [$ed get 1.0 end-1c]
    set imp [::qc::gradle::fileImports $text]
    set cur ""
    if {[regexp {\.(?:groovy|java)$} $::qc::file]} {
        set short [file rootname [file tail $::qc::file]]
        set cur [expr {[lindex $imp 0] eq "" ? $short : "[lindex $imp 0].$short"}]
    }
    return [dict create root $root imp $imp cur $cur depth 0 \
        pre [stripCode [$ed get 1.0 $idx]] post [stripCode [$ed get $idx end-1c]]]
}

# Tipo da expressão que termina em before (o texto antes do ".").
proc qc::jvm::typeBefore {root before {idx insert}} {
    set ctx [context $root $idx]
    set code [stripCode $before]
    lassign [chainParse $code] start segs
    if {$start eq "" || ![llength $segs]} {return {}}
    return [evalSegs $ctx $segs]
}

proc qc::lang::groovy::acMembers {before} {
    if {[string index $before end] ne "."} {return {}}
    set expr [string range $before 0 end-1]
    if {[string index $expr end] in {? *}} {set expr [string range $expr 0 end-1]}
    if {[regexp {^\s*(?:import|package)\s} $before]} {return {}}
    set root [::qc::gradle::currentRoot]
    if {$root eq ""} {return {}}
    ::qc::gradle::ensure $root
    set t [::qc::jvm::typeBefore $root $expr]
    if {$t eq ""} {return {}}
    set out [::qc::jvm::items $root $t]
    # finder dinâmico sendo digitado: as continuações (And, Or, Like...)
    if {[lindex $t 0] eq "S" && [::qc::grails::isDomain $root [lindex $t 1]]} {
        set have [dict create]
        foreach x $out {dict set have [lindex $x 1] 1}
        foreach x [::qc::grails::finderItems $root [lindex $t 1] [::qc::acPrefix]] {
            if {![dict exists $have [lindex $x 1]]} {
                dict set have [lindex $x 1] 1
                lappend out $x
            }
        }
    }
    return $out
}

# Sugestões sem "x.": os membros da própria classe (com os herdados e os
# dos traits do Grails: render, redirect, params...), sem os de Object e
# do GDK.
proc qc::jvm::bareItems {root prefix} {
    set ctx [context $root]
    set cur [dict get $ctx cur]
    if {$cur eq "" || [classInfo $root $cur] eq ""} {return {}}
    set out {}
    foreach it [items $root [list C $cur {}] 1] {
        if {[string match $prefix* [lindex $it 1]]} {lappend out $it}
    }
    return $out
}

# --- documentação e F12 ---------------------------------------------------------

# Fonte da classe fqn: o arquivo do projeto, ou extraído do -sources.jar
# (ou do src.zip do Java) para ~/.cache/qconsole/gradle/src/; "" se não houver.
proc qc::jvm::sourceFor {root fqn} {
    upvar #0 ::qc::gradle::G G
    set p [::qc::gradle::srcFile $root $fqn]
    if {$p ne ""} {return $p}
    set jar [jarFor $root $fqn]
    if {$jar eq ""} {return ""}
    set outer [string map {. /} [regsub {\$.*$} $fqn {}]]
    if {$jar eq $G($root,jdk)} {
        set sj $G($root,jdksrc)
        set tag [file rootname [file tail $jar]]
    } elseif {[dict exists $G($root,srcjar) $jar]} {
        set sj [dict get $G($root,srcjar) $jar]
        set tag [file rootname [file tail $sj]]
    } else {
        return ""
    }
    if {$sj ne "" && [file isdirectory $sj]} {
        # árvore de fontes (ex.: o Kawa compilado do próprio repositório)
        foreach ext {.java .groovy} {
            set f [file join $sj $outer$ext]
            if {[file isfile $f]} {return $f}
        }
        return ""
    }
    if {$sj eq "" || ![file isfile $sj]} {return ""}
    set base [file join [::qc::gradle::cacheBase] gradle src $tag]
    foreach ext {.java .groovy} {
        set dest [file join $base $outer$ext]
        if {[file isfile $dest]} {return $dest}
    }
    if {[catch {zipIndex $sj} idx]} {return ""}
    foreach ext {.java .groovy} {
        set e [srcEntry $sj $idx $outer$ext]
        if {$e eq ""} {continue}
        if {[catch {zipRead $sj $e} data]} {return ""}
        set dest [file join $base $outer$ext]
        file mkdir [file dirname $dest]
        set f [open $dest wb]
        puts -nonewline $f $data
        close $f
        return $dest
    }
    return ""
}

# Entrada do zip de fontes: direta ou com o módulo na frente (src.zip do
# Java 9+: java.base/java/util/List.java).
proc qc::jvm::srcEntry {sj idx name} {
    variable SE
    if {[dict exists $idx $name]} {return $name}
    if {![info exists SE($sj)]} {
        set SE($sj) [dict create]
        foreach k [dict keys $idx] {
            set i [string first / $k]
            if {$i > 0} {dict set SE($sj) [string range $k $i+1 end] $k}
        }
    }
    if {[dict exists $SE($sj) $name]} {return [dict get $SE($sj) $name]}
    return ""
}

# Declaração no fonte: {linha coluna assinatura documentação}. what =
# class (name = nome curto), method (com n parâmetros, -1 = qualquer; types
# = nomes simples dos tipos esperados, para escolher entre sobrecargas) ou
# field. Linha 0 = não achada.
proc qc::jvm::declIn {text what name {n -1} {types {}}} {
    set lines [split $text \n]
    set N [::qc::reQuote $name]
    switch -- $what {
        class {set re {\m(?:class|interface|enum|record|trait|@interface)\s+@N\M}}
        method {set re {^\s*(?:@[[:alnum:]_.]+(?:\([^)]*\))?\s+)*[^=;(){}]*[[:alnum:]_>\]]\s+@N\s*\(}}
        default {set re {^\s*[^=;(){}]*[[:alnum:]_>\]]\s+@N\s*(?:=|;|$)}}
    }
    set re [string map [list @N $N] $re]
    set best 0
    set bscore -1
    set i 0
    foreach l $lines {
        incr i
        if {![regexp -- $re $l]} {continue}
        if {[regexp {^\s*(?:\*|//|return\M|throw\M|new\M)} $l]} {continue}
        if {$what ne "method" || $n < 0} {
            set best $i
            break
        }
        set sig [join [lrange $lines $i-1 $i+4] " "]
        set a [string first ( $sig [string first $name $sig]]
        set z [matchFwd $sig $a]
        if {$a < 0 || $z <= $a} {
            if {!$best} {set best $i}
            continue
        }
        set pas [splitTop [string range $sig $a+1 $z-1]]
        if {[string trim [join $pas ""]] eq ""} {set pas {}}
        if {[llength $pas] != $n} {
            if {!$best} {set best $i}
            continue
        }
        # pontos: tipos que batem com os esperados
        set score 0
        foreach pa $pas want $types {
            set pa [regsub -all {@[[:alnum:]_.]+(?:\([^)]*\))?\s*} $pa ""]
            set pa [regsub -all {<[^<>]*>} [regsub -all {<[^<>]*>} $pa ""] ""]
            regsub {\.\.\.} $pa {[]} pa
            if {[regexp {([[:alnum:]_$.]+(?:\[\])*)\s+[[:alnum:]_]+\s*$} $pa -> pt]
                && [regsub {^.*\.} $pt {}] eq $want} {
                incr score
            }
        }
        if {$score > $bscore} {
            set bscore $score
            set best $i
            if {$score == [llength $types]} {break}
        }
    }
    if {!$best} {return {0 0 "" {}}}
    # assinatura: até a chave, ";" ou "=" (no máximo 4 linhas)
    set sig ""
    set lim [expr {$what eq "method" ? 4 : 1}]
    for {set k $best} {$k < $best + $lim && $k <= [llength $lines]} {incr k} {
        set l [lindex $lines $k-1]
        append sig " " [string trim $l]
        if {[regexp "\[\{;=\]" $l]} {break}
    }
    set sig [string trim [regsub {\s*(?:\{.*|;.*|=.*)$} [string trim $sig] ""]]
    set col [string first $name [lindex $lines $best-1]]
    return [list $best [expr {max($col, 0)}] $sig [docAbove $lines $best]]
}

proc qc::jvm::matchFwd {s a} {
    set d 0
    set len [string length $s]
    for {set k $a} {$k < $len} {incr k} {
        set c [string index $s $k]
        if {$c eq "("} {incr d} elseif {$c eq ")"} {if {[incr d -1] == 0} {return $k}}
    }
    return -1
}

# Comentário /** ... */ logo acima da linha L (pulando anotações), em texto.
proc qc::jvm::docAbove {lines L} {
    set k [expr {$L - 1}]
    while {$k >= 1 && [regexp {^\s*@} [lindex $lines $k-1]]} {incr k -1}
    if {$k < 1 || ![regexp {\*/\s*$} [lindex $lines $k-1]]} {return {}}
    set end $k
    while {$k >= 1 && ![regexp {/\*\*} [lindex $lines $k-1]]} {
        incr k -1
        if {$end - $k > 300} {return {}}
    }
    if {$k < 1} {return {}}
    return [docText [join [lrange $lines $k-1 $end-1] \n]]
}

# Javadoc/Groovydoc -> linhas de texto (sem HTML, até ~14 linhas).
proc qc::jvm::docText {c} {
    regsub {^\s*/\*\*} $c "" c
    regsub {\*/\s*$} $c "" c
    regsub -all -line {^\s*\*[ ]?} $c "" c
    regsub -all {\{@(?:code|literal)\s+([^{}]*)\}} $c {\1} c
    regsub -all {\{@link(?:plain)?\s+(?:[^{}\s(]|\([^)]*\))+\s+([^{}]+)\}} $c {\1} c
    regsub -all {\{@link(?:plain)?\s+((?:[^{}\s(]|\([^)]*\))+)\s*\}} $c {\1} c
    regsub -all {\{@[[:alpha:]]+\s*([^{}]*)\}} $c {\1} c
    regsub -all {(^|[\s(])#} $c {\1} c
    regsub -all {#} $c . c
    regsub -all -nocase {<\s*(?:p|br|li|/ul|/ol|pre|/pre|h[1-6])[^>]*>} $c \n c
    regsub -all {<[^>]+>} $c "" c
    set c [string map {&lt; < &gt; > &amp; & &quot; \" &nbsp; " " &#64; @} $c]
    set out {}
    set blank 0
    foreach l [split $c \n] {
        set l [string trimright $l]
        if {[string trim $l] eq ""} {
            if {[llength $out] && !$blank} {lappend out ""}
            set blank 1
            continue
        }
        set blank 0
        if {[regexp {^\s*@(?:param|return|throws|exception)\M} $l] && [llength $out]
            && [lindex $out end] ne ""} {
            lappend out ""
        }
        # quebra linhas longas
        set l [string trim $l]
        while {[string length $l] > 100} {
            set i [string last " " $l 100]
            if {$i < 40} {set i 100}
            lappend out [string range $l 0 $i-1]
            set l [string trim [string range $l $i end]]
        }
        lappend out $l
    }
    while {[llength $out] && [lindex $out end] eq ""} {set out [lrange $out 0 end-1]}
    if {[llength $out] > 14} {set out [list {*}[lrange $out 0 12] …]}
    return $out
}

# Nome simples da erasure de um tipo, como no fonte (List, String[], T).
proc qc::jvm::simpleName {t} {
    switch -- [lindex $t 0] {
        C {return [regsub {^.*[.$]} [lindex $t 1] {}]}
        A {return "[simpleName [lindex $t 1]]\[\]"}
        T - P - U {return [lindex $t 1]}
    }
    return ""
}

# Item de definição (formato de qc::findDefs) da classe fqn.
proc qc::jvm::classDef {root fqn} {
    set short [regsub {^.*[.$]} $fqn {}]
    set src [sourceFor $root $fqn]
    set disp [string map {$ .} $fqn]
    if {$src eq "" || [catch {srcText $src} text]} {
        return [list [string map {. /} $fqn].class "" $short 0 0 $disp {} {}]
    }
    lassign [declIn $text class $short] line col sig doc
    if {!$line} {set line 1}
    return [list $src "" $short $line $col [expr {$sig ne "" ? $sig : $disp}] $doc {}]
}

# Entre os métodos ms, os que aceitam os argumentos do texto argText (pelo
# número e, se der, pelo tipo de cada um).
proc qc::jvm::pickOverload {root at ms argText} {
    set as [expr {[string trim $argText] eq "" ? {} : [splitTop $argText]}]
    # argumentos nomeados (chave: valor) viram um Map, o 1º parâmetro
    set pos {}
    set named 0
    foreach x $as {
        if {[regexp {^\s*(?:[[:alnum:]_]+|'[^']*'|"[^"]*")\s*:(?!:)} $x]} {set named 1} else {lappend pos $x}
    }
    if {$named} {set as [list {[:]} {*}$pos]}
    set n [llength $as]
    set same [lmap m $ms {
        if {[lindex $m 1] ne "method" || [llength [lindex $m 3]] != $n} {continue}
        set m
    }]
    if {[llength $same] <= 1} {return [expr {[llength $same] ? $same : $ms}]}
    set ctx [context $root $at]
    set ts [lmap a $as {evalExpr $ctx $a}]
    set best {}
    set bs -1
    foreach m $same {
        set sc 0
        set ok 1
        foreach p [lindex $m 3] t $ts {
            set pt [concrete [lindex $p 0]]
            if {$t eq "" || $pt eq ""} {continue}
            if {$pt eq $t} {
                incr sc 2
            } elseif {[lindex $pt 0] eq "C" && [lindex $t 0] eq "C"
                && [isA $root [lindex $t 1] [lindex $pt 1]]} {
                # Object aceita tudo: vale menos que um tipo mais específico
                if {[lindex $pt 1] ne "java.lang.Object"} {incr sc}
            } else {
                set ok 0
            }
        }
        if {!$ok} {continue}
        if {$sc > $bs} {
            set bs $sc
            set best [list $m]
        } elseif {$sc == $bs} {
            lappend best $m
        }
    }
    return [expr {[llength $best] ? $best : $same}]
}

# Item de definição do membro m (de qc::jvm::members).
proc qc::jvm::memberDef {root m} {
    lassign $m n kind st ps ret decl dep gdkf getter self
    set pd [join [lmap p $ps {string trim "[tdisp [lindex $p 0]] [lindex $p 1]"}] ", "]
    set disp [expr {$kind eq "method" ? "[tdisp $ret] $n\($pd)" : "[tdisp $ret] $n"}]
    if {$decl ne ""} {append disp "   — [string map {$ .} [regsub {^.*\.} $decl {}]]"}
    set src [expr {$decl eq "" ? "" : [sourceFor $root $decl]}]
    if {$src eq "" || [catch {srcText $src} text]} {
        set f [expr {$decl eq "" ? "" : "[string map {. /} $decl].class"}]
        return [list $f "" $n 0 0 $disp {} {}]
    }
    switch -- $kind {
        method {
            set types [lmap p $ps {simpleName [lindex $p 0]}]
            if {$gdkf} {set types [list [regsub {^.*\.} $self {}] {*}$types]}
            lassign [declIn $text method $n [llength $types] $types] line col sig doc
            # tag de TagLib: "def nome = { attrs, body -> }"
            if {!$line} {lassign [declIn $text field $n] line col sig doc}
        }
        prop {
            lassign [declIn $text method $getter 0] line col sig doc
            if {!$line} {lassign [declIn $text field $n] line col sig doc}
        }
        default {lassign [declIn $text field $n] line col sig doc}
    }
    if {!$line} {
        lassign [declIn $text class [regsub {^.*[.$]} $decl {}]] line col
        if {!$line} {set line 1}
        set sig ""
        set doc {}
    }
    return [list $src "" $n $line $col [expr {$sig ne "" ? $sig : $disp}] $doc {}]
}

# hook defsAt (dica e F12): "x.nome" pelos membros do tipo de x;
# "Classe" pelo fonte da classe (dependências e Java). O resto fica com a
# busca normal ("-").
proc qc::lang::groovy::defsAt {name at} {
    set root [::qc::gradle::currentRoot]
    if {$root eq ""} {return -}
    set ed $::qc::ed
    set before [$ed get "$at linestart" $at]
    if {[string index $before end] eq "."} {
        set expr [string range $before 0 end-1]
        if {[string index $expr end] in {? *}} {set expr [string range $expr 0 end-1]}
        if {[regexp {^\s*(?:import|package)\s} $before]} {
            set f [string trim [regsub {^\s*(?:import|package)\s+(?:static\s+)?} $before ""]]$name
            if {[::qc::jvm::known $root $f]} {return [list [::qc::jvm::classDef $root $f]]}
            return -
        }
        set t [::qc::jvm::typeBefore $root $expr $at]
        if {$t eq ""} {return -}
        set ms [lmap m [::qc::jvm::members $root $t] {
            if {[lindex $m 0] ne $name} {continue}
            set m
        }]
        # chamada: as sobrecargas que aceitam os argumentos
        set after [$ed get "$at + [string length $name]c" "$at + [string length $name]c + 5 lines"]
        if {[regexp {^\s*\(} $after]} {
            set a [string first ( $after]
            set z [::qc::jvm::matchFwd $after $a]
            if {$z > $a} {set ms [::qc::jvm::pickOverload $root $at $ms [string range $after $a+1 $z-1]]}
        }
        set out [lmap m [lrange $ms 0 5] {::qc::jvm::memberDef $root $m}]
        return [expr {[llength $out] ? $out : "-"}]
    }
    if {![string is upper [string index $name 0]]} {
        # nome solto: membro herdado ou de trait do Grails (render, params...),
        # se não for declarado no próprio arquivo
        set N [::qc::reQuote $name]
        set code [::qc::jvm::stripCode [$ed get 1.0 end-1c]]
        set re [string map [list @N $N] {([[:alpha:]_][[:alnum:]_.<>,\[\]]*)[ \t]+@N\M}]
        foreach {- w} [regexp -all -inline -- $re $code] {
            if {$w in {def var val final} || $w ni $::qc::jvm::notType} {return -}
        }
        set ctx [::qc::jvm::context $root $at]
        set cur [dict get $ctx cur]
        if {$cur eq ""} {return -}
        set ms [lmap m [::qc::jvm::members $root [list C $cur {}]] {
            lassign $m n kind st ps ret decl dep gdkf
            if {$n ne $name || $gdkf || $decl in [list $cur java.lang.Object]} {continue}
            set m
        }]
        if {![llength $ms]} {return -}
        set after [$ed get "$at + [string length $name]c" "$at + [string length $name]c + 5 lines"]
        if {[regexp {^\s*\(} $after]} {
            set a [string first ( $after]
            set z [::qc::jvm::matchFwd $after $a]
            if {$z > $a} {set ms [::qc::jvm::pickOverload $root $at $ms [string range $after $a+1 $z-1]]}
        }
        return [lmap m [lrange $ms 0 5] {::qc::jvm::memberDef $root $m}]
    }
    if {[string is upper [string index $name 0]]} {
        set imp [::qc::gradle::fileImports [$ed get 1.0 end-1c]]
        set f [::qc::jvm::resolveName $root $imp $name]
        if {$f ne "" && [::qc::gradle::srcFile $root $f] eq ""} {
            return [list [::qc::jvm::classDef $root $f]]
        }
    }
    return -
}
