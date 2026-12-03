# Grails (7+) -- convenções dos artefatos, usadas por lang/groovy-members.tcl:
#   - domínios (grails-app/domain, ou @Entity): GormEntity<Domínio> (save,
#     validate, errors... e os estáticos get, list, where, findAll,
#     withTransaction...), id/version, propriedades de hasMany, belongsTo e
#     hasOne, e os finders dinâmicos (findByTitulo, findAllByAutorAndAno,
#     countBy..., com And/Or e comparadores: Like, Ilike, GreaterThan...);
#   - controllers (grails.artefact.Controller e RestResponder: render,
#     redirect, respond, params, session...), interceptors e taglibs
#     (grails.artefact.TagLibrary: out, pageScope...);
#   - "g.tag" (e outros namespaces) com as tags das TagLibs dos jars e do
#     projeto.
# Os métodos dos traits (GormEntity, Controller...) vêm dos próprios jars do
# projeto; só os nomes das interfaces estão aqui.

namespace eval qc::grails {
    variable NS ;# NS(<raiz>) = {chave namespaces}
    array set NS {}
    # estáticos de configuração dos domínios (não aparecem como membros)
    variable config {
        constraints mapping hasMany belongsTo hasOne mappedBy transients embedded
        namedQueries fetchMode mapWith searchable autowire auditable
    }
    variable ifaces {
        controller {grails.artefact.Controller grails.artefact.controller.RestResponder}
        interceptor {grails.artefact.Interceptor}
        taglib {grails.artefact.TagLibrary}
    }
    variable finderOps {
        findAllBy {L} findBy {D} countBy {I} findOrCreateBy {D} findOrSaveBy {D}
    }
    # comparadores: nome -> nº de argumentos (por ora só informativo)
    variable comparators {
        Like 1 Ilike 1 Rlike 1 NotEqual 1 GreaterThan 1 GreaterThanEquals 1 LessThan 1
        LessThanEquals 1 Between 2 InList 1 NotInList 1 InRange 1 IsNull 0 IsNotNull 0
        IsEmpty 0 IsNotEmpty 0
    }
}

# Tipo do artefato pelo caminho: domain, controller, interceptor, taglib,
# service ou "".
proc qc::grails::artefact {path {code ""}} {
    if {[regexp {/grails-app/(domain|controllers|taglib|services)/} $path -> d]} {
        switch -- $d {
            domain {return domain}
            controllers {
                return [expr {[string match *Interceptor.* [file tail $path]] ? "interceptor" : "controller"}]
            }
            taglib {return taglib}
            services {return service}
        }
    }
    set re {(?:^|\n)\s*@(?:grails\.gorm\.annotation\.|jakarta\.persistence\.|javax\.persistence\.)?Entity\M}
    if {[regexp $re $code]} {
        return domain
    }
    return ""
}

# Interfaces implícitas do artefato (só as que existem no classpath).
proc qc::grails::implicitIfaces {root art fqn} {
    variable ifaces
    set out {}
    if {$art eq "domain"} {
        if {[::qc::jvm::known $root org.grails.datastore.gorm.GormEntity]} {
            lappend out [list C org.grails.datastore.gorm.GormEntity [list [list C $fqn {}]]]
        }
    } elseif {[dict exists $ifaces $art]} {
        foreach f [dict get $ifaces $art] {
            if {[::qc::jvm::known $root $f]} {lappend out [list C $f {}]}
        }
    }
    return $out
}

# Membros a mais de um domínio: id, version e as associações declaradas em
# hasMany (Set<Tipo>), belongsTo e hasOne (no formato [nome: Tipo]).
proc qc::grails::domainExtras {root code imp mems} {
    variable config
    set have [lmap m $mems {lindex $m 0}]
    set out {}
    foreach n {id version} {
        if {$n ni $have} {lappend out [list $n field 0 {} {C java.lang.Long {}} 0]}
    }
    foreach {key set} {hasMany 1 belongsTo 0 hasOne 0} {
        if {![regexp "\\mstatic\\s+(?:\[\[:alnum:\]_<>,\\s\]+\\s+)?$key\\s*=\\s*\\\[(\[^\\\]\]*)\\\]" $code -> body]} {
            continue
        }
        foreach pair [::qc::jvm::splitTop $body] {
            if {![regexp {^\s*([[:alnum:]_]+)\s*:\s*([[:alnum:]_.]+)\s*$} $pair -> n ty]} {continue}
            if {$n in $have} {continue}
            lappend have $n
            set t [::qc::jvm::parseTypeStr $root $imp $ty]
            if {$set} {set t [list C java.util.Set [list $t]]}
            lappend out [list $n field 0 {} $t 0]
        }
    }
    return $out
}

proc qc::grails::isDomain {root fqn} {
    set ci [::qc::jvm::classInfo $root $fqn]
    return [expr {$ci ne "" && [dict exists $ci domain] && [dict get $ci domain]}]
}

# Propriedades persistentes do domínio: {nome tipo ...}.
proc qc::grails::domainProps {root fqn} {
    set ci [::qc::jvm::classInfo $root $fqn]
    if {$ci eq ""} {return {}}
    set out {}
    foreach m [dict get $ci members] {
        lassign $m n kind st ps ret
        if {$kind eq "field" && !$st && $n ne "version"} {lappend out $n $ret}
    }
    return $out
}

proc qc::grails::cap {s} {
    return [string toupper [string index $s 0]][string range $s 1 end]
}

proc qc::grails::opRet {code fqn} {
    switch -- $code {
        L {return [list C java.util.List [list [list C $fqn {}]]]}
        I {return {C java.lang.Integer {}}}
    }
    return [list C $fqn {}]
}

# Finders de uma propriedade (para a lista de membros estáticos), no
# formato de qc::jvm::members.
proc qc::grails::finderMembers {root fqn} {
    variable finderOps
    set out {}
    foreach {n t} [domainProps $root $fqn] {
        foreach {op code} $finderOps {
            set pn [string tolower [string index $n 0]][string range $n 1 end]
            lappend out [list $op[cap $n] method 1 [list [list $t $pn]] \
                [opRet $code $fqn] $fqn 0 0]
        }
        lappend out [list listOrderBy[cap $n] method 1 [list [list {C java.util.Map {}} params]] \
            [opRet L $fqn] $fqn 0 0]
    }
    return $out
}

# Continuações do finder que está sendo digitado (findByTitulo -> ...Like,
# ...And, ...Or; findByTituloAnd -> ...Autor): itens {rótulo palavra ""}.
# Sem prefixo (logo depois de "Domínio."), dois níveis de cada operação.
proc qc::grails::finderItems {root fqn prefix} {
    variable finderOps
    variable comparators
    if {$prefix eq ""} {
        set out {}
        foreach {o -} $finderOps {lappend out {*}[finderItems $root $fqn $o]}
        return $out
    }
    set op ""
    foreach {o code} $finderOps {
        if {[string match $o* $prefix] && [string length $o] > [string length $op]} {
            set op $o
            set rc $code
        }
    }
    if {$op eq ""} {return {}}
    set rest [string range $prefix [string length $op] end]
    set props [lmap {n t} [domainProps $root $fqn] {cap $n}]
    set cmps [dict keys $comparators]
    # lê o que já está completo: Prop [Comparador] (And|Or Prop [Comparador])*
    set pos 0
    set last start
    set nargs 0
    while 1 {
        set s [string range $rest $pos end]
        if {$last in {prop cmp}} {
            if {[regexp {^(And|Or)} $s m]} {
                incr pos [string length $m]
                set last join
                continue
            }
            if {$last eq "prop"} {
                set best ""
                foreach c $cmps {
                    if {[string match $c* $s] && [string length $c] > [string length $best]} {set best $c}
                }
                if {$best ne ""} {
                    incr pos [string length $best]
                    incr nargs [expr {[dict get $comparators $best] - 1}]
                    set last cmp
                    continue
                }
            }
            break
        }
        set best ""
        foreach p $props {
            if {[string match $p* $s] && [string length $p] > [string length $best]} {set best $p}
        }
        if {$best eq ""} {break}
        incr pos [string length $best]
        incr nargs
        set last prop
    }
    set base $op[string range $rest 0 $pos-1]
    set words {}
    switch -- $last {
        start - join {
            # já com o próximo nível: Prop, PropComparador, PropAnd/OrProp
            foreach p $props {
                lappend words $base$p 1
                foreach c $cmps {lappend words $base$p$c 1}
                foreach j {And Or} {
                    foreach p2 $props {lappend words $base$p$j$p2 1}
                }
            }
        }
        prop {
            foreach c $cmps {lappend words $base$c [dict get $comparators $c]}
            lappend words ${base}And 0 ${base}Or 0
        }
        cmp {lappend words ${base}And 0 ${base}Or 0}
    }
    set rt [::qc::jvm::tdisp [opRet $rc $fqn]]
    return [lmap {w -} $words {list "$w  $rt" $w ""}]
}

# Tipo de retorno de um finder dinâmico (Domínio.findAllBy... etc.).
proc qc::grails::finderType {root fqn name} {
    if {![isDomain $root $fqn]} {return {}}
    if {[regexp {^(?:findAllBy|listOrderBy|findAllWhere)} $name]} {return [opRet L $fqn]}
    if {[regexp {^(?:findBy|findOrCreateBy|findOrSaveBy|findWhere|findOrCreateWhere|findOrSaveWhere)} $name]} {
        return [opRet D $fqn]
    }
    if {[regexp {^countBy} $name]} {return [opRet I $fqn]}
    return {}
}

# --- namespaces de tags (g.link, g.message...) -----------------------------------

# dict namespace -> dict tag -> classe da TagLib.
proc qc::grails::namespaces {root} {
    variable NS
    upvar #0 ::qc::gradle::G G
    set pc [::qc::gradle::srcClasses $root]
    set key [list [expr {[info exists G($root,stamp)] ? $G($root,stamp) : ""}] [dict size $pc] \
        [expr {[info exists ::qc::gradle::S($root,t)] ? $::qc::gradle::S($root,t) / 60000 : 0}]]
    if {[info exists NS($root)] && [lindex $NS($root) 0] eq $key} {return [lindex $NS($root) 1]}
    set out [dict create]
    set libs {}
    if {[info exists G($root,cls)]} {
        dict for {short items} [dict filter $G($root,cls) key *TagLib] {
            foreach it $items {
                if {[lindex $it 1] eq "c"} {lappend libs [lindex $it 0]}
            }
        }
    }
    dict for {short items} [dict filter $pc key *TagLib] {
        foreach it $items {lappend libs [lindex $it 0]}
    }
    foreach fqn $libs {
        set ns [tagNamespace $root $fqn]
        if {$ns eq ""} {continue}
        foreach m [::qc::jvm::members $root [list C $fqn {}]] {
            lassign $m n kind st ps ret decl
            if {$st || $decl ne $fqn || $kind ni {field prop} || [::qc::jvm::simpleName $ret] ni {Closure Object}} {
                continue
            }
            if {[::qc::jvm::simpleName $ret] eq "Object" && [::qc::gradle::srcFile $root $fqn] eq ""} {continue}
            dict set out $ns $n $fqn
        }
    }
    set NS($root) [list $key $out]
    return $out
}

# Namespace da TagLib: "static namespace = 'x'" no fonte; g para as do
# Grails e as do projeto sem namespace.
proc qc::grails::tagNamespace {root fqn} {
    set src [::qc::jvm::sourceFor $root $fqn]
    if {$src ne "" && ![catch {::qc::jvm::srcText $src} text]} {
        set re {\mstatic\s+(?:final\s+)?(?:String\s+|def\s+)?namespace\s*=\s*['"]([[:alnum:]_]+)['"]}
        if {[regexp $re $text -> ns]} {
            return $ns
        }
        if {[::qc::gradle::srcFile $root $fqn] ne ""} {return g}
    }
    if {[string match org.grails.plugins.web.taglib.* $fqn]} {return g}
    return ""
}

# Membros de {NS namespace}: as tags, como métodos (attrs).
proc qc::grails::nsMembers {root ns} {
    set d [namespaces $root]
    if {![dict exists $d $ns]} {return {}}
    set out {}
    foreach n [lsort [dict keys [dict get $d $ns]]] {
        lappend out [list $n method 0 [list [list {C java.util.Map {}} attrs]] {U tag} \
            [dict get $d $ns $n] 0 0]
    }
    return $out
}
