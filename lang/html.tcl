# HTML e GSP (Groovy Server Pages, do Grails).
#
# Destaque: tags, atributos e valores; dentro de <script> e <style> o
# destaque do JavaScript/CSS (lang/javascript.tcl, lang/css.tcl), também nos
# atributos style="..." e on*="..."; <script type="application/json"> como
# JSON e <script type="text/x-template"> como HTML. No GSP, ${...} e
# <% ... %> com o destaque do Groovy, inclusive dentro de valores de
# atributos e de <script>; comentários %{-- --}% e <%-- --%>.
#
# Edição: ao digitar o ">" de uma tag de abertura, o fechamento é inserido
# depois do cursor; "</" completa o nome da tag aberta mais próxima (e
# alinha com ela); Enter entre <div>|</div> abre um bloco indentado; "<"
# sugere tags e, dentro de uma tag, as letras sugerem atributos.
#
# F12/Ctrl+clique: href/src/action levam ao arquivo (href="#x" e
# for="x" ao id="x"); class="..." às regras .classe do <style> e das
# folhas de estilo ligadas. No GSP, convenções do Grails: template="..."
# (_nome.gsp), controller="..." e action="..." (controlador e ação, também
# em ${createLink(controller: 'x', action: 'y')}), code="..." (i18n),
# <meta name="layout" content="x">, <asset:* src="...">, <prefixo:tag> (taglib).
#
# Verificação embutida: tags não fechadas ou trocadas, fechamento sem
# abertura, id e atributo repetidos, comentário/${/<% sem fechamento.
# Formatação embutida: reindenta pelas tags (o conteúdo de <pre> e
# <textarea> não muda; <script>, <style>, comentários e tags de várias
# linhas mantêm a indentação relativa). Ctrl+R: HTML abre no navegador;
# GSP verifica.

namespace eval qc::lang::html {
    variable void {
        area base br col embed hr img input link meta param source track wbr
        keygen command basefont frame isindex
    }
    # fechamento opcional: nunca é erro faltar
    variable optEnd {
        html head body li dt dd p rt rp optgroup option colgroup caption
        thead tbody tfoot tr td th
    }
    # abrir um destes fecha um <p> aberto
    variable pClosers {
        address article aside blockquote details dialog div dl fieldset
        figcaption figure footer form h1 h2 h3 h4 h5 h6 header hgroup hr main
        menu nav ol p pre section table ul
    }
    variable RE

    proc ci {w} {
        join [lmap c [split $w ""] {
            if {[string is alpha $c]} {format {[%s%s]} [string toupper $c] [string tolower $c]} else {set c}
        }] ""
    }

    # ${...} do GSP (dois níveis de chaves; strings com aspas dentro)
    # tclint-disable line-length
    set E1 {\{(?:[^{}"']|"(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'|\{[^{}]*\})*\}}
    set EXPR [string map [list @E1 $E1] {\$\{(?:[^{}"']|"(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'|@E1)*\}}]
    set EXPRO [string map [list @E1 $E1] {\$\{(?:[^{}"']|"(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'|@E1)*\}?}]
    set SCR {<%(?:[^%]|%(?!>))*%>}
    set SCRO {<%(?:[^%]|%(?!>))*(?:%>)?}
    set HATTR {(?:[^<>"']|"[^"]*"|'[^']*')}
    # tag dentro de um valor de atributo no GSP: href="<g:createLink .../>"
    set INNER [string map [list @X $EXPR] {<[A-Za-z][-\w:.]*(?:[^<>"'$]|\$(?!\{)|@X|'[^']*'|"(?:[^"$]|\$(?!\{)|@X)*")*>}]
    set M [list @X $EXPR @S $SCR @I $INNER]
    set GV2 [string map $M {"(?:[^"$<]|\$(?!\{)|@X|@S|<(?![A-Za-z%])|@I)*"}]
    set GV1 [string map $M {'(?:[^'$<]|\$(?!\{)|@X|@S|<(?![A-Za-z%])|@I)*'}]
    set GATTR [string map [list @X $EXPR @S $SCR @V2 $GV2 @V1 $GV1] {(?:[^<>"'$]|\$(?!\{)|@X|@S|@V2|@V1)}]
    set SC [ci script]
    set ST [ci style]
    foreach {k A} [list h $HATTR g $GATTR] {
        set RE(markup,$k) [string map [list @A $A] {</?[A-Za-z][-\w:.]*(?:@A)*>?}]
        set RE(raw,$k) [string map [list @A $A @SC $SC @ST $ST] {<@SC\M(?:@A)*>(?:[^<]|<(?!/@SC\M))*(?:</@SC\s*>)?|<@ST\M(?:@A)*>(?:[^<]|<(?!/@ST\M))*(?:</@ST\s*>)?}]
        set RE(open,$k) [string map [list @A $A] {\A<[A-Za-z][-\w:.]*(?:@A)*>}]
        set RE(typed,$k) [string map [list @A $A] {<([A-Za-z][-\w:.]*)(?:@A)*>$}]
    }
    set RE(inner) "\\A$INNER"
    set RE(nstag) [string map [list @A $GATTR] {</?[A-Za-z]\w*:[-\w.]+(?:@A)*>}]
    set RE(comment) {<!--(?:[^-]|-(?!->))*(?:-->)?}
    set RE(doctype) {<!(?!--)[^>]*>?}
    set RE(pi) {<\?(?:[^?]|\?(?!>))*(?:\?>)?}
    set RE(gcom1) {%\{--(?:[^-]|-(?!-\}%))*(?:--\}%)?}
    set RE(gcom2) {<%--(?:[^-]|-(?!-%>))*(?:--%>)?}
    set RE(scr) $SCRO
    set RE(expr) $EXPRO
    set RE(entity) {&(?:[A-Za-z][A-Za-z0-9]*|#[0-9]+|#[xX][0-9a-fA-F]+);}
    # varredura do documento inteiro (verificação, formatação, digitação)
    set RE(scan,h) "$RE(comment)|$RE(doctype)|$RE(pi)|$RE(raw,h)|$RE(markup,h)"
    set RE(scan,g) "$RE(gcom1)|$RE(gcom2)|$RE(comment)|$RE(doctype)|$RE(scr)|$RE(expr)|$RE(raw,g)|$RE(markup,g)"
    # tclint-enable line-length
    unset E1 EXPR EXPRO SCR SCRO HATTR INNER M GV2 GV1 GATTR SC ST k A
}

# tclint-disable line-length
qc::language html [list \
    name HTML ext {.html .htm .xhtml .shtml} comment "<!--" commentEnd "-->" \
    indent 2 autoPairs {\"\" () [] \{\}} \
    tokens [list \
        comment $qc::lang::html::RE(comment) \
        directive $qc::lang::html::RE(doctype) \
        directive $qc::lang::html::RE(pi) \
        rawblk $qc::lang::html::RE(raw,h) \
        markup $qc::lang::html::RE(markup,h) \
        constant $qc::lang::html::RE(entity) \
        word {[A-Za-z_][-\w]*}] \
    embed {markup rawblk} \
    acTrigger {<$} \
    styles {tag {#e8bf6a {}} attr {#bababa {}} prop {#9cdcfe {}}} \
    runHint "Ctrl+R: abrir no navegador" \
    defPatterns {
        {\mid[ \t]*=[ \t]*["']([-\w:.]+)["']}
        {\mfunction[ \t]+([A-Za-z_$][\w$]*)}
        {\m(?:const|let|var)[ \t]+([A-Za-z_$][\w$]*)[ \t]*=}
    } \
    linters {
        {name htmlhint label HTMLHint exe {htmlhint} args {--format unix %F}
         config {.htmlhintrc} configArg {--config %P}
         errPatterns {{%F:([0-9]+):([0-9]+):}} warnRe {\[warn}}
    } \
    formatters {
        {name prettier label prettier exe {prettier} args {--parser html %F} output stdout}
    }]

qc::language gsp [list \
    name GSP ext {.gsp} comment "%\{--" commentEnd "--\}%" \
    indent 4 autoPairs {\"\" () [] \{\}} \
    tokens [list \
        comment $qc::lang::html::RE(gcom1) \
        comment $qc::lang::html::RE(gcom2) \
        comment $qc::lang::html::RE(comment) \
        directive $qc::lang::html::RE(doctype) \
        scriptlet $qc::lang::html::RE(scr) \
        gexpr $qc::lang::html::RE(expr) \
        rawblk $qc::lang::html::RE(raw,g) \
        markup $qc::lang::html::RE(markup,g) \
        constant $qc::lang::html::RE(entity) \
        word {[A-Za-z_][-\w]*}] \
    embed {markup rawblk scriptlet gexpr} \
    acTrigger {<$|<[A-Za-z]\w*:$} \
    styles {tag {#e8bf6a {}} attr {#bababa {}} prop {#9cdcfe {}}} \
    runHint "Ctrl+R: verificar" \
    defPatterns {
        {\mid[ \t]*=[ \t]*["']([-\w:.]+)["']}
        {\m(?:var|status)[ \t]*=[ \t]*["']([A-Za-z_]\w*)["']}
        {\mfunction[ \t]+([A-Za-z_$][\w$]*)}
        {\m(?:const|let|var|def)[ \t]+([A-Za-z_$][\w$]*)[ \t]*=}
    }]
# tclint-enable line-length

qc::template html "Página HTML5" {<!DOCTYPE html>
<html lang="pt-BR">
  <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>Página</title>
    <style>
      body {
        font-family: system-ui, sans-serif;
        margin: 2rem;
      }
    </style>
  </head>
  <body>
    <h1>Olá</h1>
    <p id="msg">Clique no botão.</p>
    <button onclick="ola()">OK</button>
    <script>
      function ola() {
        document.getElementById('msg').textContent = 'Olá, mundo!';
      }
    </script>
  </body>
</html>
}

qc::template gsp "View com layout" {<!DOCTYPE html>
<html>
<head>
    <meta name="layout" content="main"/>
    <title><g:message code="default.list.label" args="['Item']" default="Itens"/></title>
</head>
<body>
    <h1>${titulo ?: 'Itens'}</h1>
    <g:if test="${flash.message}">
        <div class="message" role="status">${flash.message}</div>
    </g:if>
    <table>
        <g:each in="${itens}" var="item" status="i">
            <tr class="${(i % 2) == 0 ? 'even' : 'odd'}">
                <td><g:link action="show" id="${item.id}">${item.nome}</g:link></td>
            </tr>
        </g:each>
    </table>
    <g:render template="rodape" model="[total: itens.size()]"/>
</body>
</html>
}

namespace eval qc::lang::gsp {}

# --- destaque ------------------------------------------------------------------

proc qc::lang::html::embed {tag str} {
    return [embedTok $tag $str 0]
}

proc qc::lang::gsp::embed {tag str} {
    return [::qc::lang::html::embedTok $tag $str 1]
}

# Faixas {tag início fim} dentro de um token (fim exclusivo).
proc qc::lang::html::embedTok {tag str gsp} {
    switch -- $tag {
        markup {return [lexTag $str 0 $gsp]}
        rawblk {return [lexRaw $str $gsp]}
        scriptlet {return [lexScriptlet $str 0]}
        gexpr {return [lexExpr $str 0 [string length $str] 0]}
    }
    return {}
}

# Tag (de abertura ou fechamento): nome, atributos e valores.
proc qc::lang::html::lexTag {s base gsp} {
    if {![regexp -indices {^</?[A-Za-z][-\w:.]*} $s m]} {return {}}
    set ne [expr {[lindex $m 1] + 1}]
    set out [list [list tag $base [expr {$base + $ne}]]]
    lappend out {*}[lexAttrs $s $ne $base $gsp]
    return $out
}

proc qc::lang::html::lexAttrs {s p base gsp} {
    set n [string length $s]
    set out {}
    while {$p < $n} {
        set c [string index $s $p]
        if {[string is space $c]} {
            incr p
            continue
        }
        if {$c eq ">" || ($c eq "/" && [string index $s $p+1] eq ">")} {
            set e [expr {$c eq ">" ? $p + 1 : $p + 2}]
            lappend out [list tag [expr {$base + $p}] [expr {$base + $e}]]
            set p $e
            continue
        }
        if {$gsp && $c eq "\$" && [string index $s $p+1] eq "\{"} {
            set e [exprEnd $s $p]
            lappend out {*}[lexExpr $s $p $e $base]
            set p $e
            continue
        }
        if {$gsp && $c eq "<" && [string index $s $p+1] eq "%"} {
            set e [string first %> $s $p]
            set e [expr {$e < 0 ? $n : $e + 2}]
            lappend out {*}[lexScriptlet [string range $s $p $e-1] [expr {$base + $p}]]
            set p $e
            continue
        }
        if {[regexp -indices -start $p {\A(?:[^\s=/>"'<$]|\$(?!\{))+} $s r]} {
            lassign $r a z
            set aname [string tolower [string range $s $a $z]]
            lappend out [list attr [expr {$base + $a}] [expr {$base + $z + 1}]]
            set p [expr {$z + 1}]
            if {[regexp -indices -start $p {\A\s*=\s*} $s r]} {
                set p [expr {[lindex $r 1] + 1}]
                set ve [valueEnd $s $p $gsp]
                lappend out {*}[lexValue $s $p $ve $base $gsp $aname]
                set p $ve
            }
            continue
        }
        incr p
    }
    return $out
}

# Fim (exclusivo) do valor de atributo que começa em p.
proc qc::lang::html::valueEnd {s p gsp} {
    variable RE
    set n [string length $s]
    set q [string index $s $p]
    if {$q ni {\" '}} {
        if {$gsp && $q eq "\$" && [string index $s $p+1] eq "\{"} {return [exprEnd $s $p]}
        regexp -indices -start $p {\A[^\s>]*} $s r
        return [expr {[lindex $r 1] + 1}]
    }
    set i [expr {$p + 1}]
    while {$i < $n} {
        set c [string index $s $i]
        if {$c eq $q} {return [expr {$i + 1}]}
        if {$gsp && $c eq "\$" && [string index $s $i+1] eq "\{"} {
            set i [exprEnd $s $i]
            continue
        }
        if {$gsp && $c eq "<"} {
            if {[string index $s $i+1] eq "%"} {
                set k [string first %> $s $i]
                set i [expr {$k < 0 ? $n : $k + 2}]
                continue
            }
            if {[regexp -indices -start $i $RE(inner) $s r]} {
                set i [expr {[lindex $r 1] + 1}]
                continue
            }
        }
        incr i
    }
    return $n
}

# Fim (exclusivo) da expressão ${...} que começa em i (no "$").
proc qc::lang::html::exprEnd {s i} {
    set n [string length $s]
    set d 0
    for {set k [expr {$i + 1}]} {$k < $n} {incr k} {
        set c [string index $s $k]
        if {$c eq "\{"} {
            incr d
        } elseif {$c eq "\}"} {
            incr d -1
            if {$d == 0} {return [expr {$k + 1}]}
        } elseif {$c eq "\"" || $c eq "'"} {
            for {incr k} {$k < $n && [string index $s $k] ne $c} {incr k} {
                if {[string index $s $k] eq "\\"} {incr k}
            }
        }
    }
    return $n
}

# Valor de atributo s[a, e): string; style= como CSS, on*= como JavaScript;
# no GSP, ${...}, <% %> e tags dentro do valor.
proc qc::lang::html::lexValue {s a e base gsp aname} {
    variable RE
    set q [string index $s $a]
    set quoted [expr {$q in {\" '}}]
    set ia [expr {$quoted ? $a + 1 : $a}]
    set ie [expr {$quoted && $e - 1 > $a && [string index $s $e-1] eq $q ? $e - 1 : $e}]
    set inner [string range $s $ia $ie-1]
    set out {}
    if {$gsp && [regexp {\$\{|<%|<[A-Za-z]} $inner]} {
        set seg $ia
        set p $ia
        while {$p < $ie} {
            set c [string index $s $p]
            set x -1
            set rs {}
            if {$c eq "\$" && [string index $s $p+1] eq "\{"} {
                set x [expr {min([exprEnd $s $p], $ie)}]
                set rs [lexExpr $s $p $x $base]
            } elseif {$c eq "<" && [string index $s $p+1] eq "%"} {
                set k [string first %> $s $p]
                set x [expr {$k < 0 || $k + 2 > $ie ? $ie : $k + 2}]
                set rs [lexScriptlet [string range $s $p $x-1] [expr {$base + $p}]]
            } elseif {$c eq "<" && [regexp -indices -start $p $RE(inner) $s r] && [lindex $r 1] < $ie} {
                set x [expr {[lindex $r 1] + 1}]
                set rs [lexTag [string range $s $p $x-1] [expr {$base + $p}] 1]
            }
            if {$x < 0} {
                incr p
                continue
            }
            if {$p > $seg} {lappend out [list string [expr {$base + $seg}] [expr {$base + $p}]]}
            lappend out {*}$rs
            set p $x
            set seg $x
        }
        if {$ie > $seg} {lappend out [list string [expr {$base + $seg}] [expr {$base + $ie}]]}
    } elseif {$aname eq "style" || [regexp {^on[a-z]+$} $aname]} {
        set id [expr {$aname eq "style" ? "css" : "javascript"}]
        lappend out {*}[::qc::embedLex $id $inner [expr {$base + $ia}]]
    } else {
        return [list [list string [expr {$base + $a}] [expr {$base + $e}]]]
    }
    if {$quoted} {
        lappend out [list string [expr {$base + $a}] [expr {$base + $ia}]]
        if {$ie < $e} {lappend out [list string [expr {$base + $ie}] [expr {$base + $e}]]}
    }
    return $out
}

# ${...} em s[a, e): delimitadores e Groovy dentro.
proc qc::lang::html::lexExpr {s a e base} {
    set out [list [list annot [expr {$base + $a}] [expr {$base + min($a + 2, $e)}]]]
    set closed [expr {$e - 1 > $a + 1 && [string index $s $e-1] eq "\}"}]
    set ie [expr {$closed ? $e - 1 : $e}]
    if {$ie > $a + 2} {
        lappend out {*}[::qc::embedLex groovy [string range $s $a+2 $ie-1] [expr {$base + $a + 2}]]
    }
    if {$closed} {lappend out [list annot [expr {$base + $e - 1}] [expr {$base + $e}]]}
    return $out
}

# <% ... %>, <%= ... %>, <%@ page ... %>
proc qc::lang::html::lexScriptlet {str base} {
    regexp {^<%[=@!]?} $str m
    set ml [string length $m]
    set n [string length $str]
    set closed [expr {$n >= $ml + 2 && [string range $str end-1 end] eq "%>"}]
    set ie [expr {$closed ? $n - 2 : $n}]
    set out [list [list annot $base [expr {$base + $ml}]]]
    set inner [string range $str $ml $ie-1]
    if {$m eq "<%@"} {
        if {[regexp -indices {^\s*([A-Za-z]+)} $inner -> w]} {
            lassign $w wa wz
            lappend out [list keyword [expr {$base + $ml + $wa}] [expr {$base + $ml + $wz + 1}]]
            lappend out {*}[lexAttrs $inner [expr {$wz + 1}] [expr {$base + $ml}] 0]
        }
    } else {
        lappend out {*}[::qc::embedLex groovy $inner [expr {$base + $ml}]]
    }
    if {$closed} {lappend out [list annot [expr {$base + $ie}] [expr {$base + $n}]]}
    return $out
}

# Linguagem do conteúdo de <script>/<style> (pela tag e pelo type=).
proc qc::lang::html::rawLang {tname open gsp} {
    if {$tname eq "style"} {return css}
    if {![regexp -nocase {\mtype\s*=\s*["']?([^"'\s>]+)} $open -> ty]} {return javascript}
    set ty [string tolower $ty]
    if {[regexp {javascript|ecmascript|^module$|babel|jsx|^text/js} $ty]} {return javascript}
    if {[regexp {json|importmap} $ty]} {return json}
    if {[regexp {template|html|handlebars|tmpl|mustache|knockout|kendo|underscore} $ty]} {
        return [expr {$gsp ? "gsp" : "html"}]
    }
    return ""
}

# <script ...>corpo</script> e <style>: tags, corpo na linguagem dele; no
# GSP, ${...}, <% %> e tags com prefixo (g:, asset:...) dentro do corpo.
proc qc::lang::html::lexRaw {s gsp} {
    variable RE
    set k [expr {$gsp ? "g" : "h"}]
    if {![regexp -indices -- $RE(open,$k) $s m]} {return [lexTag $s 0 $gsp]}
    set oe [expr {[lindex $m 1] + 1}]
    set open [string range $s 0 $oe-1]
    set out [lexTag $open 0 $gsp]
    regexp {^<([A-Za-z]+)} $open -> tname
    set tname [string tolower $tname]
    set ce [string length $s]
    set cs $ce
    if {[regexp -indices {</[A-Za-z]+\s*>$} $s c] && [lindex $c 0] >= $oe} {set cs [lindex $c 0]}
    set body [string range $s $oe $cs-1]
    set lang [rawLang $tname $open $gsp]
    set bl [expr {$lang eq "" ? {} : [::qc::embedLex $lang $body $oe]}]
    if {$gsp && [regexp {\$\{|<%|<[A-Za-z]\w*:|</[A-Za-z]\w*:} $body]} {
        set holes {}
        set extra {}
        set last 0
        set cands {}
        foreach r [regexp -all -indices -inline {\$\{|<%} $body] {lappend cands [lindex $r 0]}
        foreach r [regexp -all -indices -inline -- $RE(nstag) $body] {lappend cands $r}
        foreach r [lsort -integer -index 0 $cands] {
            set p [lindex $r 0]
            if {$p < $last} {continue}
            if {[string index $body $p] eq "\$"} {
                set x [exprEnd $body $p]
                lappend extra {*}[lexExpr $body $p $x $oe]
            } elseif {[string range $body $p $p+1] eq "<%"} {
                set q [string first %> $body $p]
                set x [expr {$q < 0 ? [string length $body] : $q + 2}]
                lappend extra {*}[lexScriptlet [string range $body $p $x-1] [expr {$oe + $p}]]
            } else {
                set x [expr {[lindex $r 1] + 1}]
                lappend extra {*}[lexTag [string range $body $p $x-1] [expr {$oe + $p}] 1]
            }
            lappend holes [list [expr {$oe + $p}] [expr {$oe + $x}]]
            set last $x
        }
        set bl [concat [cutRanges $bl $holes] $extra]
    }
    lappend out {*}$bl
    if {$cs < $ce} {lappend out [list tag $cs $ce]}
    return $out
}

# Faixas {tag a e} sem os trechos holes ({a e} em ordem).
proc qc::lang::html::cutRanges {ranges holes} {
    set out {}
    foreach r $ranges {
        lassign $r t a e
        foreach h $holes {
            lassign $h ha he
            if {$he <= $a || $ha >= $e} {continue}
            if {$ha > $a} {lappend out [list $t $a $ha]}
            set a $he
            if {$a >= $e} {break}
        }
        if {$a < $e} {lappend out [list $t $a $e]}
    }
    return $out
}

# --- estrutura do documento ----------------------------------------------------

# Eventos do texto, em ordem: {tipo nome início fim extra} (fim exclusivo).
#   open     extra = {autoFechada fechada {{atributo início} ...} id}
#   close    extra = fechada
#   raw      extra = {fechada inícioCorpo fimCorpo}  (<script>, <style>)
#   comment doctype pi expr: extra = fechado
#   scriptlet: extra = {fechado código}
proc qc::lang::html::scan {text gsp} {
    variable RE
    set k [expr {$gsp ? "g" : "h"}]
    set out {}
    foreach r [regexp -all -indices -inline -- $RE(scan,$k) $text] {
        lassign $r a z
        set e [expr {$z + 1}]
        set m [string range $text $a $z]
        set two [string range $m 0 1]
        if {[string match <!--* $m] || [string match %\{--* $m] || [string match <%--* $m]} {
            set end [expr {[string match <!--* $m] ? "-->" : [string match %* $m] ? "--\}%" : "--%>"}]
            lappend out [list comment "" $a $e [expr {[string length $m] >= 7 && [string match *$end $m]}]]
        } elseif {$two eq "<!" || $two eq "<?"} {
            lappend out [list doctype "" $a $e [string match *> $m]]
        } elseif {$two eq "<%"} {
            set closed [expr {[string length $m] >= 4 && [string match *%> $m]}]
            set code [string range $m 2 [expr {$closed ? "end-2" : "end"}]]
            lappend out [list scriptlet "" $a $e [list $closed [string trimleft $code =@!]]]
        } elseif {$two eq "\$\{"} {
            lappend out [list expr "" $a $e [string match *\} $m]]
        } elseif {$two eq "</"} {
            regexp {^</([A-Za-z][-\w:.]*)} $m -> name
            lappend out [list close [normName $name] $a $e [string match *> $m]]
        } else {
            regexp {^<([A-Za-z][-\w:.]*)} $m -> name
            set name [normName $name]
            if {$name in {script style} && [regexp -indices -- $RE(open,$k) $m om]} {
                set bs [expr {$a + [lindex $om 1] + 1}]
                set closed [regexp -indices {</[A-Za-z]+\s*>$} $m cm]
                set be [expr {$closed && $a + [lindex $cm 0] >= $bs ? $a + [lindex $cm 0] : $e}]
                if {$be == $e} {set closed 0}
                lappend out [list raw $name $a $e [list $closed $bs $be]]
                continue
            }
            set attrs {}
            foreach ar [lexTag $m 0 $gsp] {
                lassign $ar t ra re
                if {$t eq "attr"} {
                    lappend attrs [list [string tolower [string range $m $ra $re-1]] [expr {$a + $ra}]]
                }
            }
            set id ""
            regexp {\sid\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>"']+))} $m -> i1 i2 i3
            if {[info exists i1]} {
                set id $i1$i2$i3
                unset i1 i2 i3
            }
            lappend out [list open $name $a $e [list [string match */> $m] [string match *> $m] $attrs $id]]
        }
    }
    return $out
}

# Tags HTML não distinguem maiúsculas; as com prefixo (g:if) distinguem.
proc qc::lang::html::normName {name} {
    if {[string first : $name] >= 0} {return $name}
    return [string tolower $name]
}

# Abrir "new" fecha implicitamente o elemento "top"?
proc qc::lang::html::implied {new top} {
    variable pClosers
    switch -- $new {
        li {return [expr {$top eq "li"}]}
        dt - dd {return [expr {$top in {dt dd}}]}
        tr {return [expr {$top in {tr td th}}]}
        td - th {return [expr {$top in {td th}}]}
        thead - tbody - tfoot {return [expr {$top in {thead tbody tfoot tr td th}}]}
        option {return [expr {$top eq "option"}]}
        optgroup {return [expr {$top in {option optgroup}}]}
        rt - rp {return [expr {$top in {rt rp}}]}
        body {return [expr {$top eq "head"}]}
    }
    return [expr {$top eq "p" && $new in $pClosers}]
}

proc qc::lang::html::lineStarts {text} {
    set starts {0}
    foreach r [regexp -all -inline -indices \n $text] {
        lappend starts [expr {[lindex $r 0] + 1}]
    }
    return $starts
}

proc qc::lang::html::lineCol {starts pos} {
    set L [lsearch -bisect -integer $starts $pos]
    return [list [expr {$L + 1}] [expr {$pos - [lindex $starts $L] + 1}]]
}

# Pilha de elementos abertos ({nome início} ...) depois dos eventos evs;
# um <script>/<style> sem fechamento no fim fica no topo.
proc qc::lang::html::openStack {evs} {
    variable void
    set stack {}
    foreach ev $evs {
        lassign $ev k name a e x
        switch -- $k {
            open {
                lassign $x self closed
                if {$self || $name in $void} {continue}
                while {[llength $stack] && [implied $name [lindex $stack end 0]]} {
                    set stack [lrange $stack 0 end-1]
                }
                lappend stack [list $name $a]
            }
            close {
                for {set i [llength $stack]} {[incr i -1] >= 0} {} {
                    if {[lindex $stack $i 0] eq $name} {
                        set stack [lrange $stack 0 $i-1]
                        break
                    }
                }
            }
            raw {
                if {![lindex $x 0]} {lappend stack [list $name $a]}
            }
        }
    }
    return $stack
}

# --- verificação ---------------------------------------------------------------

# {linha coluna mensagem aviso?} ...
proc qc::lang::html::check {text gsp} {
    variable void
    variable optEnd
    set starts [lineStarts $text]
    set probs {}
    set stack {}
    set ids [dict create]
    foreach ev [scan $text $gsp] {
        lassign $ev k name a e x
        set where [lineCol $starts $a]
        switch -- $k {
            comment {
                if {!$x} {lappend probs [list {*}$where "comentário sem fechamento"]}
            }
            doctype {
                if {!$x} {lappend probs [list {*}$where "declaração sem \">\""]}
            }
            scriptlet {
                if {![lindex $x 0]} {lappend probs [list {*}$where "<% sem %>"]}
            }
            expr {
                if {!$x} {lappend probs [list {*}$where "\$\{ sem \}"]}
            }
            raw {
                if {![lindex $x 0]} {lappend probs [list {*}$where "<$name> sem </$name>"]}
            }
            open {
                lassign $x self closed attrs id
                if {!$closed} {
                    lappend probs [list {*}$where "tag <$name sem \">\""]
                    continue
                }
                set seen [dict create]
                foreach at $attrs {
                    lassign $at an ap
                    if {[dict exists $seen $an]} {
                        lappend probs [list {*}[lineCol $starts $ap] "atributo $an repetido" 1]
                    }
                    dict set seen $an 1
                }
                if {$id ne "" && ![regexp {\$\{|<%} $id]} {
                    if {[dict exists $ids $id]} {
                        lappend probs [list {*}$where \
                            "id \"$id\" repetido (o anterior está na linha [dict get $ids $id])" 1]
                    } else {
                        dict set ids $id [lindex $where 0]
                    }
                }
                if {$self || $name in $void} {continue}
                while {[llength $stack] && [implied $name [lindex $stack end 0]]} {
                    set stack [lrange $stack 0 end-1]
                }
                lappend stack [list $name $a]
            }
            close {
                if {!$x} {
                    lappend probs [list {*}$where "tag </$name sem \">\""]
                    continue
                }
                if {$name in $void} {
                    lappend probs [list {*}$where "</$name> desnecessário (<$name> não tem fechamento)" 1]
                    continue
                }
                set i [llength $stack]
                while {[incr i -1] >= 0 && [lindex $stack $i 0] ne $name} {}
                if {$i < 0} {
                    lappend probs [list {*}$where "</$name> sem <$name> aberto"]
                    continue
                }
                foreach o [lrange $stack $i+1 end] {
                    lassign $o on oa
                    if {$on in $optEnd} {continue}
                    lappend probs [list {*}[lineCol $starts $oa] \
                        "<$on> não foi fechado (fechou-se </$name> na linha [lindex $where 0])"]
                }
                set stack [lrange $stack 0 $i-1]
            }
        }
    }
    foreach o $stack {
        lassign $o on oa
        if {$on in $optEnd} {continue}
        lappend probs [list {*}[lineCol $starts $oa] "<$on> não foi fechado"]
    }
    return [lsort -integer -index 0 [lsort -integer -index 1 $probs]]
}

proc qc::lang::html::lint {text} {
    return [check $text 0]
}

proc qc::lang::gsp::lint {text} {
    return [::qc::lang::html::check $text 1]
}

# --- formatação ----------------------------------------------------------------

# Largura da indentação (tab = w colunas).
proc qc::lang::html::leadWidth {line w} {
    regexp {^[ \t]*} $line ws
    return [expr {[string length [string map [list \t [string repeat " " $w]] $ws]]}]
}

# Chaves abertas menos fechadas num trecho de Groovy (fora de strings).
proc qc::lang::html::braceDelta {code} {
    set code [regsub -all {"(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'} $code ""]
    return [expr {[regexp -all {\{} $code] - [regexp -all {\}} $code]}]
}

# Aplica um evento à pilha de elementos da formatação (nomes; "%{" = bloco
# aberto num scriptlet). Elemento sem fechamento no documento (e que não é
# de fechamento opcional) conta como vazio.
proc qc::lang::html::fmtApply {stackVar ev closedNames} {
    upvar 1 $stackVar stack
    variable void
    variable optEnd
    lassign $ev k name a e x
    switch -- $k {
        open {
            lassign $x self closed
            if {$self || !$closed || $name in $void
                    || (![dict exists $closedNames $name] && $name ni $optEnd)} {return}
            while {[llength $stack] && [implied $name [lindex $stack end]]} {
                set stack [lrange $stack 0 end-1]
            }
            lappend stack $name
        }
        close {
            set i [lsearch -exact $stack $name]
            if {$i < 0} {return}
            set i [lindex [lsearch -exact -all $stack $name] end]
            set stack [lrange $stack 0 $i-1]
        }
        scriptlet {
            set d [braceDelta [lindex $x 1]]
            for {} {$d > 0} {incr d -1} {lappend stack "%\{"}
            for {} {$d < 0 && [lindex $stack end] eq "%\{"} {incr d} {
                set stack [lrange $stack 0 end-1]
            }
        }
    }
}

proc qc::lang::html::reformat {text} {
    return [fmt $text 0]
}

proc qc::lang::gsp::reformat {text} {
    return [::qc::lang::html::fmt $text 1]
}

proc qc::lang::html::fmt {text gsp} {
    set w [::qc::lget indent [expr {$gsp ? "gsp" : "html"}]]
    set text [string trimright $text]
    set lines [split $text \n]
    set starts [lineStarts $text]
    set evs [scan $text $gsp]
    set closedNames [dict create]
    foreach ev $evs {
        if {[lindex $ev 0] eq "close"} {dict set closedNames [lindex $ev 1] 1}
    }
    set nev [llength $evs]
    set stack {}
    set out {}
    set ei 0 ;# próximo evento a aplicar
    set last -1 ;# último evento aplicado
    array set info {} ;# evento de várias linhas: {indent. original, nova, profundidade, mín. do corpo}
    set nl [llength $lines]
    for {set L 0} {$L < $nl} {incr L} {
        set line [string trimright [lindex $lines $L]]
        set s [lindex $starts $L]
        set nextS [expr {$L + 1 < $nl ? [lindex $starts $L+1] : [string length $text] + 1}]
        set content [string trimleft $line " \t"]
        set lead [leadWidth $line $w]
        set f [expr {$s + [string length $line] - [string length $content]}]
        if {"pre" in $stack || "textarea" in $stack} {
            # conteúdo pré-formatado: como está
            lappend out [lindex $lines $L]
        } elseif {$last >= 0 && [lindex $evs $last 3] > $s} {
            # continuação de um evento de várias linhas
            lassign [lindex $evs $last] k name a e x
            lassign $info($last) oInd nInd depth bmin
            if {$content eq ""} {
                lappend out ""
            } else {
                switch -- $k {
                    raw {
                        set be [lindex $x 2]
                        if {$f >= $be} {
                            set ni [expr {$depth * $w}]
                        } else {
                            set ni [expr {($depth + 1) * $w + max(0, $lead - $bmin)}]
                        }
                    }
                    open - close {
                        if {$lead > $oInd} {
                            set ni [expr {$nInd + $lead - $oInd}]
                        } elseif {[regexp {^/?>} $content]} {
                            set ni $nInd
                        } else {
                            set ni [expr {$nInd + $w}]
                        }
                    }
                    default {
                        set ni [expr {max(0, $nInd + $lead - $oInd)}]
                    }
                }
                lappend out [string repeat " " $ni]$content
            }
        } elseif {$content eq ""} {
            lappend out ""
        } else {
            # fechamentos no começo da linha voltam um nível
            set pos $f
            set back 0
            while {$ei < $nev && [lindex $evs $ei 2] == $pos} {
                set ev [lindex $evs $ei]
                set k [lindex $ev 0]
                if {$k eq "close"} {
                    fmtApply stack $ev $closedNames
                    set last $ei
                    incr ei
                    set pos [lindex $ev 3]
                    while {[string is space -strict [string index $text $pos]]
                            && [string index $text $pos] ne "\n"} {incr pos}
                    continue
                }
                if {$k eq "open"} {
                    set nm [lindex $ev 1]
                    while {[llength $stack] && [implied $nm [lindex $stack end]]} {
                        set stack [lrange $stack 0 end-1]
                    }
                } elseif {$k eq "scriptlet" && [string match \}* [string trim [lindex $ev 4 1]]]
                        && [lindex $stack end] eq "%\{"} {
                    set back 1
                }
                break
            }
            set ni [expr {max(0, [llength $stack] - $back) * $w}]
            lappend out [string repeat " " $ni]$content
        }
        set nInd [expr {[string length [lindex $out end]] - [string length [string trimleft [lindex $out end] " "]]}]
        # eventos que começam nesta linha
        while {$ei < $nev && [lindex $evs $ei 2] < $nextS} {
            set ev [lindex $evs $ei]
            lassign $ev k name a e x
            if {$e > $nextS} {
                set bmin 0
                if {$k eq "raw"} {
                    lassign $x - bs be
                    set bmin 1000000
                    foreach bl [lrange [split [string range $text $bs $be-1] \n] 1 end] {
                        if {[string trim $bl] ne ""} {set bmin [expr {min($bmin, [leadWidth $bl $w])}]}
                    }
                }
                set info($ei) [list $lead $nInd [llength $stack] $bmin]
            }
            fmtApply stack $ev $closedNames
            set last $ei
            incr ei
        }
    }
    return [join $out \n]\n
}

# --- digitação -----------------------------------------------------------------

proc qc::lang::html::isGsp {} {
    return [expr {$::qc::lang eq "gsp"}]
}

# Dentro de conteúdo que não é marcação (<script>, <style>, ${}, <% %>,
# comentário)?
proc qc::lang::html::inCode {idx} {
    set tags [$::qc::ed tag names $idx]
    foreach t {rawblk scriptlet gexpr comment} {
        if {$t in $tags} {return 1}
    }
    return 0
}

# hook charTyped: ">" de uma tag de abertura insere o fechamento depois do
# cursor; "</" completa o nome da tag aberta mais próxima.
proc qc::lang::html::charTyped {ch} {
    variable RE
    variable void
    set ed $::qc::ed
    set gsp [isGsp]
    set k [expr {$gsp ? "g" : "h"}]
    if {$ch eq ">"} {
        if {[inCode "insert -2c"]} {return 0}
        set before [$ed get "insert -3000c" insert]
        if {![regexp -- $RE(typed,$k) $before -> name]} {return 0}
        if {[string index $before end-1] eq "/"} {return 0}
        set name [normName $name]
        if {$name in $void} {return 0}
        # já tem fechamento (aberturas e fechamentos do nome se equilibram)?
        set q [::qc::reQuote $name]
        set all [$ed get 1.0 end-1c]
        set opens [regexp -all -nocase -- "<$q\(?!\[-\\w:.\])(?:\[^<>\]*\[^/\])?>" $all]
        set closes [regexp -all -nocase -- "</$q\\s*>" $all]
        if {$opens <= $closes} {return 0}
        $ed insert insert "</$name>"
        $ed mark set insert "insert -[string length "</$name>"]c"
        return 1
    }
    if {$ch eq "/"} {
        set before [$ed get "insert linestart" insert]
        if {![string match *</ $before]} {return 0}
        set tags [$ed tag names "insert -2c"]
        if {"string" in $tags || "comment" in $tags} {return 0}
        set stack [openStack [scan [$ed get 1.0 "insert -2c"] $gsp]]
        if {![llength $stack]} {return 0}
        lassign [lindex $stack end] name off
        # dentro de <script>/<style>, só o fechamento dele
        if {[inCode "insert -2c"] && $name ni {script style}} {return 0}
        set after [$ed get insert "insert lineend"]
        if {[string match -nocase $name* $after]} {return 0}
        $ed insert insert "$name>"
        # o fechamento já estava logo adiante (inserido pelo ">"): é o mesmo
        if {[regexp -nocase -- "^</[::qc::reQuote $name]\\s*>" [$ed get insert "insert lineend"] m]} {
            $ed delete insert "insert +[string length $m]c"
        }
        if {[regexp {^[ \t]*</$} $before]} {
            set oi [$ed index "1.0 + $off chars"]
            regexp {^[ \t]*} [$ed get "$oi linestart" "$oi lineend"] ows
            set n [expr {[string length $before] - 2}]
            if {$n > 0} {$ed delete "insert linestart" "insert linestart +${n}c"}
            $ed insert "insert linestart" $ows
        }
        return 1
    }
    return 0
}

proc qc::lang::gsp::charTyped {ch} {
    return [::qc::lang::html::charTyped $ch]
}

# hook newlineIndent: um nível a mais depois de uma tag que abre (ou de "{"
# dentro de <script>/<style>); Enter entre <div>|</div> abre um bloco.
proc qc::lang::html::newlineIndent {} {
    variable void
    set ed $::qc::ed
    set w [::qc::indentStr]
    set before [$ed get "insert linestart" insert]
    set after [$ed get insert "insert lineend"]
    regexp {^[ \t]*} $before ws
    set gsp [isGsp]
    if {[$ed compare insert > "insert linestart"] && [inCode "insert -1c"]
            && ![regexp -nocase {<(?:script|style)\M[^<]*>\s*$} $before]} {
        set code [string trimright $before]
        set open [string index $code end]
        if {$open in {\{ ( [}} {
            set next [string index [string trimleft $after] 0]
            if {"$open$next" in {\{\} () []}} {
                $ed insert insert "\n$ws$w"
                set m [$ed index insert]
                $ed insert insert "\n$ws"
                $ed mark set insert $m
                return -code break
            }
            return $ws$w
        }
        return $ws
    }
    set net 0
    foreach ev [scan $before $gsp] {
        lassign $ev k name a e x
        switch -- $k {
            open {
                lassign $x self closed
                if {!$self && $name ni $void} {incr net}
            }
            close {incr net -1}
            raw {
                if {![lindex $x 0]} {incr net}
            }
            scriptlet {incr net [braceDelta [lindex $x 1]]}
        }
    }
    if {$net > 0 && [regexp {^\s*</} $after]} {
        $ed insert insert "\n$ws$w"
        set m [$ed index insert]
        $ed insert insert "\n$ws"
        $ed mark set insert $m
        return -code break
    }
    return [expr {$net > 0 ? "$ws$w" : $ws}]
}

proc qc::lang::gsp::newlineIndent {} {
    tailcall ::qc::lang::html::newlineIndent
}

# --- autocompletar -------------------------------------------------------------

namespace eval qc::lang::html {
    variable tags {
        a abbr address area article aside audio b base bdi bdo blockquote body
        br button canvas caption cite code col colgroup data datalist dd del
        details dfn dialog div dl dt em embed fieldset figcaption figure footer
        form h1 h2 h3 h4 h5 h6 head header hgroup hr html i iframe img input
        ins kbd label legend li link main map mark menu meta meter nav noscript
        object ol optgroup option output p param picture pre progress q rp rt
        ruby s samp script search section select slot small source span strong
        style sub summary sup svg table tbody td template textarea tfoot th
        thead time title tr track u ul var video wbr
    }
    variable globalAttrs {
        id class style title lang dir hidden tabindex accesskey contenteditable
        draggable spellcheck translate role inert popover autofocus
        aria-label aria-labelledby aria-describedby aria-hidden aria-expanded
        aria-controls aria-current aria-live data- onclick onchange oninput
        onsubmit onkeydown onkeyup onfocus onblur onmouseover onmouseout onload
    }
    variable attrs {
        a {href target rel download hreflang type referrerpolicy}
        area {alt coords shape href target rel download}
        audio {src controls autoplay loop muted preload crossorigin}
        base {href target}
        blockquote {cite}
        button {type name value disabled form formaction formmethod popovertarget}
        canvas {width height}
        col {span}
        colgroup {span}
        data {value}
        del {cite datetime}
        details {open name}
        dialog {open}
        embed {src type width height}
        fieldset {disabled form name}
        form {action method enctype novalidate target autocomplete name accept-charset}
        html {lang xmlns}
        iframe {src srcdoc name width height allow allowfullscreen loading referrerpolicy sandbox}
        img {src alt width height loading decoding srcset sizes usemap crossorigin}
        input {
            type name value placeholder required disabled checked readonly min max step
            pattern autocomplete multiple accept form list maxlength minlength size
        }
        ins {cite datetime}
        label {for form}
        li {value}
        link {rel href type media sizes crossorigin integrity as hreflang}
        map {name}
        meta {name content charset http-equiv property}
        meter {value min max low high optimum}
        object {data type width height name}
        ol {start reversed type}
        optgroup {label disabled}
        option {value selected disabled label}
        output {for form name}
        progress {value max}
        q {cite}
        script {src type async defer crossorigin integrity nomodule referrerpolicy}
        select {name multiple required disabled size form autocomplete}
        source {src type srcset sizes media}
        style {media}
        td {colspan rowspan headers}
        template {shadowrootmode}
        textarea {name rows cols placeholder required disabled readonly maxlength minlength wrap form autocomplete}
        th {colspan rowspan headers scope abbr}
        time {datetime}
        track {src kind srclang label default}
        video {src controls autoplay loop muted poster preload playsinline width height crossorigin}
    }
    # tags do GSP (prefixo -> {tag {atributos}})
    variable gtags {
        g {
            if {test env} else {} elseif {test env} unless {test env}
            each {in var status} collect {in expr} findAll {in expr} grep {in filter}
            while {test} set {var value scope} render {template model bean collection var plugin contextPath}
            include {controller action view model params} applyLayout {name url params}
            layoutHead {} layoutBody {} layoutTitle {default} pageProperty {name default}
            link {controller action id params mapping url absolute namespace fragment elementId class}
            createLink {controller action id params mapping url absolute namespace uri}
            resource {dir file absolute contextPath}
            form {controller action id method name url useToken class}
            uploadForm {controller action id method name url}
            textField {name value class id placeholder required}
            textArea {name value rows cols class id}
            hiddenField {name value}
            passwordField {name value class id}
            field {type name value class id}
            checkBox {name value checked class id}
            radio {name value checked class id}
            radioGroup {name labels values value}
            select {name from value optionKey optionValue noSelection multiple class id keys valueMessagePrefix}
            datePicker {name value precision years noSelection default}
            submitButton {name value class id}
            actionSubmit {value action class id}
            message {code args default error encodeAs}
            hasErrors {bean field model}
            eachError {bean field var}
            renderErrors {bean field as}
            fieldValue {bean field}
            formatDate {date format type style locale timeZone}
            formatNumber {number format type maxFractionDigits minFractionDigits locale}
            formatBoolean {boolean true false}
            paginate {total max offset controller action params next prev maxsteps}
            sortableColumn {property title titleKey defaultOrder action params}
            javascript {src library}
            cookie {name}
            header {name}
            meta {name}
            join {in delimiter}
            encodeAs {codec}
        }
        asset {
            javascript {src asset-defer} stylesheet {src href media} image {src alt width height class}
            link {href rel type} deferredScripts {} assetPath {src} script {type}
        }
        sec {
            ifLoggedIn {} ifNotLoggedIn {} ifAllGranted {roles} ifAnyGranted {roles}
            ifNotGranted {roles} access {expression url controller action}
            loggedInUserInfo {field} username {}
        }
    }
}

proc qc::lang::html::acMembers {before} {
    variable tags
    variable globalAttrs
    variable attrs
    variable gtags
    set ed $::qc::ed
    set gsp [isGsp]
    set at [$ed index "insert -[string length [::qc::acPrefix]]c"]
    if {[$ed compare $at > 1.0] && [inCode "$at -1c"]} {return {}}
    if {[regexp {<$} $before]} {
        set out $tags
        if {$gsp} {
            foreach ns [dict keys $gtags] {
                foreach t [dict keys [dict get $gtags $ns]] {lappend out $ns:$t}
            }
        }
        return $out
    }
    if {$gsp && [regexp {<([A-Za-z]\w*):$} $before -> ns]} {
        if {[dict exists $gtags $ns]} {return [dict keys [dict get $gtags $ns]]}
        return {}
    }
    # dentro de uma tag: atributos dela
    set ctx [$ed get "$at -3000c" $at]
    if {[regexp {<([A-Za-z][-\w:.]*)(?:[^<>"']|"[^"]*"|'[^']*')*\s$} $ctx -> tname]} {
        if {[string first : $tname] >= 0} {
            lassign [split $tname :] ns t
            if {[dict exists $gtags $ns $t]} {return [dict get $gtags $ns $t]}
            return {}
        }
        set tname [string tolower $tname]
        set out {}
        if {[dict exists $attrs $tname]} {set out [dict get $attrs $tname]}
        return [concat $out $globalAttrs]
    }
    return {}
}

proc qc::lang::gsp::acMembers {before} {
    return [::qc::lang::html::acMembers $before]
}

# --- navegação (F12) -------------------------------------------------------------

proc qc::lang::html::curFile {} {
    return $::qc::TB($::qc::ed,file)
}

proc qc::lang::html::baseDir {} {
    set f [curFile]
    return [expr {$f ne "" ? [file dirname $f] : [pwd]}]
}

# Item de definição (como os de findDefs) para a linha L (1-based) de f.
proc qc::lang::html::item {f L col name {sig ""}} {
    set w ""
    foreach t $::qc::tabs {
        if {$::qc::TB($t,file) eq $f && $f ne ""} {set w $t}
    }
    if {$sig eq "" && $f ne "" && [file isfile $f]} {set sig [file tail $f]}
    return [list $f $w $name $L $col $sig "" "" ""]
}

# Texto de um arquivo (da aba, se estiver aberto).
proc qc::lang::html::fileText {f} {
    foreach t $::qc::tabs {
        if {$::qc::TB($t,file) eq $f} {return [$t get 1.0 end-1c]}
    }
    if {[catch {::qc::readFile $f} txt]} {return ""}
    return $txt
}

# Ocorrências de re (com UM grupo, a posição relatada) em f: itens.
proc qc::lang::html::findIn {f re name {max 20}} {
    set txt [expr {$f eq [curFile] || $f eq "" ? [$::qc::ed get 1.0 end-1c] : [fileText $f]}]
    set starts [lineStarts $txt]
    set out {}
    foreach {all g} [regexp -all -inline -indices -- $re $txt] {
        set p [lindex [expr {[lindex $g 0] >= 0 ? $g : $all}] 0]
        lassign [lineCol $starts $p] L c
        set ln [string trim [lindex [split $txt \n] $L-1]]
        set it [item [expr {$f eq "" ? [curFile] : $f}] $L [expr {$c - 1}] $name $ln]
        if {$f eq "" || $f eq [curFile]} {lset it 1 $::qc::ed}
        lappend out $it
        if {[llength $out] >= $max} {break}
    }
    return $out
}

# Caminho de um href/src: relativo à pasta do arquivo; "/..." relativo à
# pasta aberta (ou às pastas acima do arquivo).
proc qc::lang::html::resolvePath {v} {
    set v [regsub {[?#].*$} $v ""]
    if {$v eq "" || [regexp {^(?:[a-z][-a-z0-9+.]*:|//|\$\{|<)} $v]} {return ""}
    if {[string index $v 0] eq "/"} {
        set roots {}
        if {$::qc::cfg(folder) ne ""} {lappend roots $::qc::cfg(folder)}
        set d [baseDir]
        while {1} {
            lappend roots $d
            foreach sub {web-app src/main/webapp public static} {lappend roots [file join $d $sub]}
            set up [file dirname $d]
            if {$up eq $d} {break}
            set d $up
        }
        foreach r $roots {
            set p [file join $r [string trimleft $v /]]
            if {[file exists $p]} {return [file normalize $p]}
        }
        return ""
    }
    set p [file join [baseDir] $v]
    if {[file exists $p]} {return [file normalize $p]}
    return ""
}

# Atributo sob a coluna col da linha: {nome valor início fim tag} ou {}.
# (o mais interno: href="<g:createLink controller="x"/>" dá controller).
# Com sep ":", parâmetro de um mapa do Groovy (chave: 'valor').
proc qc::lang::html::attrAt {line col ctxBefore {sep =}} {
    set pre [string range $line 0 $col-1]
    set re [expr {$sep eq "=" ? {([-\w:.@]+)\s*=\s*(["'])([^"']*)$} : {(\w+)\s*:\s*(["'])([^"']*)$}}]
    if {![regexp -indices -- $re $pre -> n q v]} {return {}}
    set qc [string range $pre {*}$q]
    regexp "^(\[^$qc\]*)" [string range $line $col end] -> rest
    set val [string range $pre {*}$v]$rest
    set a [lindex $v 0]
    set tname ""
    regexp {.*<([A-Za-z][-\w:.]*)} "$ctxBefore[string range $pre 0 [lindex $n 0]-1]" -> tname
    return [list [string range $pre {*}$n] $val $a [expr {$a + [string length $val]}] $tname]
}

# Folhas de estilo ligadas ao documento, abertas e da pasta (até 200).
proc qc::lang::html::cssFiles {text} {
    set out {}
    foreach {- h} [regexp -all -inline -nocase {<link\M[^>]*\mhref\s*=\s*["']([^"']+\.css)(?:[?#][^"']*)?["']} $text] {
        set p [resolvePath $h]
        if {$p ne ""} {lappend out $p}
    }
    foreach {- h} [regexp -all -inline {<asset:stylesheet\M[^>]*\m(?:src|href)\s*=\s*["']([^"']+)["']} $text] {
        set p [grailsAsset stylesheets $h .css]
        if {$p ne ""} {lappend out $p}
    }
    foreach t $::qc::tabs {
        if {[string match -nocase *.css $::qc::TB($t,file)]} {lappend out $::qc::TB($t,file)}
    }
    set dirs [list [baseDir]]
    set gr [grailsRoot]
    if {$gr ne ""} {lappend dirs [file join $gr grails-app assets stylesheets]}
    if {$::qc::cfg(folder) ne ""} {lappend dirs $::qc::cfg(folder)}
    set n 0
    foreach d $dirs {
        foreach f [walk $d {.css} 3] {
            lappend out $f
            if {[incr n] >= 200} {break}
        }
    }
    return [lsort -unique $out]
}

# Arquivos com as extensões exts sob dir, até depth níveis (sem pastas
# ocultas e node_modules).
proc qc::lang::html::walk {dir exts depth} {
    set out {}
    if {$depth < 0 || ![file isdirectory $dir]} {return {}}
    foreach f [glob -nocomplain -directory $dir -types f *] {
        if {[string tolower [file extension $f]] in $exts} {lappend out [file normalize $f]}
    }
    foreach d [glob -nocomplain -directory $dir -types d *] {
        if {[file tail $d] in {node_modules build target dist .git}} {continue}
        lappend out {*}[walk $d $exts [expr {$depth - 1}]]
    }
    return $out
}

# Raiz do projeto Grails (pasta com grails-app) acima do arquivo, ou "".
proc qc::lang::html::grailsRoot {} {
    set d [baseDir]
    while {1} {
        if {[file isdirectory [file join $d grails-app]]} {return $d}
        set up [file dirname $d]
        if {$up eq $d} {return ""}
        set d $up
    }
}

proc qc::lang::html::grailsAsset {kind v ext} {
    set gr [grailsRoot]
    if {$gr eq ""} {return ""}
    foreach cand [list $v $v$ext] {
        set p [file join $gr grails-app assets $kind $cand]
        if {[file isfile $p]} {return [file normalize $p]}
    }
    return ""
}

# Controlador (arquivo) de nome n; "" = o da pasta da view.
proc qc::lang::html::grailsController {n} {
    set gr [grailsRoot]
    if {$gr eq ""} {return ""}
    if {$n eq ""} {
        set views [file join $gr grails-app views]
        if {![string match $views/* [baseDir]]} {return ""}
        set rel [file split [string range [baseDir] [string length $views] end]]
        set n [lindex [lsearch -all -inline -not -exact $rel /] 0]
        if {$n eq ""} {return ""}
    }
    set cls "[string toupper [string index $n 0]][string range $n 1 end]Controller.groovy"
    foreach f [walk [file join $gr grails-app controllers] {.groovy} 8] {
        if {[file tail $f] eq $cls} {return $f}
    }
    return ""
}

# Valor de um parâmetro (atributo ou "chave: 'valor'") no contexto ctx.
proc qc::lang::html::paramIn {ctx key} {
    if {[regexp "\\m$key\\s*(?:=|:)\\s*\[\"'\](\[^\"'\]*)\[\"'\]" $ctx -> v]} {return $v}
    return ""
}

# hook defsAt: arquivos, ids e classes pelo atributo sob o cursor; no GSP,
# convenções do Grails. "-" = busca normal pelo nome.
proc qc::lang::html::defsAt {name at} {
    set ed $::qc::ed
    set gsp [isGsp]
    lassign [split $at .] L C
    set line [$ed get $L.0 "$L.0 lineend"]
    set ctxB [$ed get "$L.0 -2000c" $L.0]
    set av [attrAt $line $C $ctxB]
    set tname ""
    set aname ""
    set val ""
    if {[llength $av]} {
        lassign $av aname val va vz tname
        set aname [string tolower $aname]
        # tag inteira (para controller= junto de action=)
        set tagCtx $line
    } elseif {$gsp && [llength [set av [attrAt $line $C "" :]]]} {
        # mapa do Groovy: createLink(controller: 'x', action: 'y')
        lassign $av aname val
        set tagCtx $line
    }
    # <prefixo:tag> de uma taglib do projeto
    if {$gsp && $aname eq ""} {
        set upto [string range $line 0 [expr {$C + [string length $name] - 1}]]
        if {[regexp {</?([A-Za-z]\w*):([-\w]+)$} $upto -> ns tg] && $tg eq $name} {
            set r [taglibDefs $ns $tg]
            if {[llength $r]} {return $r}
        }
    }
    if {$aname eq ""} {return -}
    if {$gsp} {
        set r [grailsDefs $aname $val $tname $tagCtx]
        if {$r ne "-"} {return $r}
    }
    # id referenciado
    if {$aname in {for list form aria-labelledby aria-describedby aria-controls aria-owns popovertarget}
            || ($aname eq "href" && [string index $val 0] eq "#")} {
        set id [string trimleft [expr {$aname eq "href" ? $val : $name}] #]
        set r [findIn "" "\\mid\\s*=\\s*\[\"'\]([::qc::reQuote $id])\[\"'\]" $id]
        return [expr {[llength $r] ? $r : "-"}]
    }
    if {$aname eq "class"} {
        set re "\\.([::qc::reQuote $name])(?!\[-\\w\])(?=\[^;\{\}\\n\]*(?:\[\{,\]|$))"
        set r {}
        set text [$ed get 1.0 end-1c]
        # <style> do próprio documento
        foreach it [findIn "" "(?n)$re" $name] {
            set ln [lindex $it 5]
            if {![regexp {class\s*=} $ln]} {lappend r $it}
        }
        foreach f [cssFiles $text] {lappend r {*}[findIn $f "(?n)$re" $name 5]}
        return [expr {[llength $r] ? $r : "-"}]
    }
    if {$aname in {href src action data poster background cite formaction manifest srcset}
            || [regexp {\.[A-Za-z0-9]{1,5}(?:[?#]|$)} $val]} {
        set v [lindex [split $val " ,"] 0]
        set p [resolvePath $v]
        if {$p eq ""} {return -}
        if {[file isdirectory $p]} {return -}
        set frag ""
        regexp {#([-\w:.]+)$} $v -> frag
        if {$frag ne ""} {
            set r [findIn $p "\\mid\\s*=\\s*\[\"'\]([::qc::reQuote $frag])\[\"'\]" $frag 1]
            if {[llength $r]} {return $r}
        }
        return [list [item $p 1 0 [file tail $p] $p]]
    }
    return -
}

proc qc::lang::gsp::defsAt {name at} {
    return [::qc::lang::html::defsAt $name $at]
}

# Convenções do Grails para o atributo/parâmetro aname = val.
proc qc::lang::html::grailsDefs {aname val tname ctx} {
    set gr [grailsRoot]
    if {$gr eq ""} {return -}
    set views [file join $gr grails-app views]
    switch -- $aname {
        template {
            set dir [baseDir]
            set v $val
            if {[string index $v 0] eq "/"} {
                set dir [file join $views [file dirname [string trimleft $v /]]]
                set v [file tail $v]
            } elseif {[string first / $v] >= 0} {
                set dir [file join $views [file dirname $v]]
                set v [file tail $v]
            }
            set p [file join $dir _$v.gsp]
            if {[file isfile $p]} {return [list [item [file normalize $p] 1 0 _$v.gsp $p]]}
        }
        view {
            set v [regsub {\.gsp$} $val ""]
            if {[string index $v 0] eq "/"} {
                set p [file join $views [string trimleft $v /]].gsp
            } else {
                set p [file join [baseDir] $v].gsp
            }
            if {[file isfile $p]} {return [list [item [file normalize $p] 1 0 [file tail $p] $p]]}
        }
        controller {
            set p [grailsController $val]
            if {$p ne ""} {
                set cls [file rootname [file tail $p]]
                set r [findIn $p "\\mclass\\s+($cls)\\M" $cls 1]
                return [expr {[llength $r] ? $r : [list [item $p 1 0 $cls]]}]
            }
        }
        action {
            set p [grailsController [paramIn $ctx controller]]
            if {$p ne ""} {
                set q [::qc::reQuote $val]
                set mods {(?:(?:public|def|private|protected|static|[A-Z][\w<>,\s]*)[ \t]+)*}
                set r [findIn $p "(?n)^\[ \t\]*$mods\($q\)\\s*(?:\\(|=\\s*\\\{)" $val 3]
                if {[llength $r]} {return $r}
                return [list [item $p 1 0 [file rootname [file tail $p]]]]
            }
        }
        code {
            set r {}
            set q [::qc::reQuote $val]
            foreach f [lsort [glob -nocomplain -directory [file join $gr grails-app i18n] messages*.properties]] {
                lappend r {*}[findIn $f "(?n)^($q)\\s*\[=:\]" $val 1]
            }
            if {[llength $r]} {return $r}
        }
        content - name {
            if {($aname eq "content" && [regexp {name\s*=\s*["']layout["']} $ctx])
                    || ($aname eq "name" && $tname eq "g:applyLayout")} {
                set p [file join $views layouts $val.gsp]
                if {[file isfile $p]} {return [list [item [file normalize $p] 1 0 $val.gsp $p]]}
            }
        }
        src - href {
            switch -- $tname {
                asset:javascript {set kinds {javascripts .js}}
                asset:stylesheet {set kinds {stylesheets .css}}
                asset:image {set kinds {images ""}}
                default {
                    set kinds {}
                    if {[regexp {asset:|assetPath} $ctx]} {
                        set kinds {javascripts "" stylesheets "" images ""}
                    }
                }
            }
            foreach {k ext} $kinds {
                set p [grailsAsset $k $val $ext]
                if {$p ne ""} {return [list [item $p 1 0 [file tail $p] $p]]}
            }
        }
    }
    return -
}

# <ns:tag>: definição na taglib do projeto (static namespace = "ns"; "g" é
# o padrão).
proc qc::lang::html::taglibDefs {ns tg} {
    set gr [grailsRoot]
    if {$gr eq ""} {return {}}
    set r {}
    foreach f [walk [file join $gr grails-app taglib] {.groovy} 8] {
        set txt [fileText $f]
        set fns g
        regexp {static\s+(?:final\s+)?(?:String\s+)?namespace\s*=\s*["'](\w+)["']} $txt -> fns
        if {$fns ne $ns} {continue}
        lappend r {*}[findIn $f "(?n)^\[ \\t\]*(?:def|Closure)\[ \\t\]+([::qc::reQuote $tg])\\s*=" $tg 1]
        lappend r {*}[findIn $f "(?n)^\[ \\t\]*(?:def|void|Object)\[ \\t\]+([::qc::reQuote $tg])\\s*\\(" $tg 1]
    }
    return $r
}

# Ids e funções não usados: no HTML isso não indica problema.
proc qc::lang::html::unusedSkip {key} {
    return 1
}

proc qc::lang::gsp::unusedSkip {key} {
    return 1
}

# --- Ctrl+R --------------------------------------------------------------------

# HTML: abre no navegador (alterações não salvas: cópia temporária com
# <base> apontando para a pasta do arquivo).
proc qc::lang::html::run {selOnly} {
    set ed $::qc::ed
    set f [curFile]
    if {$f ne "" && ![$ed edit modified]} {
        ::qc::mdOpenExternal $f
        return
    }
    set text [$ed get 1.0 end-1c]
    set base "file://[file normalize [baseDir]]/"
    set tag "<base href=\"$base\">"
    if {![regexp -nocase {<base\M} $text]} {
        if {[regexp -nocase -indices {<head\M[^>]*>} $text m]} {
            set text "[string range $text 0 [lindex $m 1]]\n$tag[string range $text [lindex $m 1]+1 end]"
        } else {
            set text "$tag\n$text"
        }
    }
    set name [expr {$f ne "" ? [file rootname [file tail $f]] : "sem-titulo"}]
    set path [file join [::qc::tmpDir] $name.html]
    if {[catch {::qc::writeFile $path $text} err]} {
        set ::qc::status "Não foi possível gravar a cópia temporária: $err"
        return
    }
    ::qc::mdOpenExternal $path
}

proc qc::lang::gsp::run {selOnly} {
    ::qc::lint
}
