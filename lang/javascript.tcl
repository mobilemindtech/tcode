# JavaScript -- destaque, execução com Node.js, verificação de sintaxe
# (node --check) e formatação (prettier, se instalado).
#
# Também é a linguagem do conteúdo de <script> no HTML/GSP e das linhas de
# código do Pug.

# tclint-disable line-length
qc::language javascript {
    name     JavaScript
    closeFormat c
    ext      {.js .mjs .cjs}
    comment  //
    commentRe {\s*//.*$}
    indent   2
    tokens {
        directive {^#![^\n]*}
        comment   {//[^\n]*|/\*(?:[^*]|\*(?!/))*(?:\*/)?}
        string    {`(?:[^`\\]|\\.)*`?}
        string    {"(?:[^"\\\n]|\\.)*"?|'(?:[^'\\\n]|\\.)*'?}
        string    {(?:^|[=(,:;!&|?\{\}\[]|\mreturn|\mtypeof)[ \t]*(/(?![/*])(?:[^/\\\n\[]|\\.|\[(?:[^\]\\\n]|\\.)*\])+/[dgimsuvy]*)}
        number    {\m(?:0[xX][0-9a-fA-F_]+|0[bB][01_]+|0[oO][0-7_]+|[0-9][0-9_]*(?:\.[0-9_]*)?(?:[eE][-+]?[0-9]+)?n?)\M|\.[0-9]+(?:[eE][-+]?[0-9]+)?}
        annot     {@[A-Za-z_][\w.]*}
        word      {[A-Za-z_$][A-Za-z0-9_$]*}
        brace     {[][{}()]}
    }
    words {
        keyword {
            async await break case catch class const continue debugger default
            delete do else export extends finally for function if import in
            instanceof let new of return static super switch this throw try
            typeof var void while with yield get set from as
        }
        constant {true false null undefined NaN Infinity}
        builtin {
            console window document globalThis Math JSON Object Array String
            Number Boolean Promise Map Set WeakMap WeakSet Symbol Date RegExp
            Error TypeError RangeError BigInt Reflect Proxy Intl require module
            exports process Buffer fetch setTimeout setInterval clearTimeout
            clearInterval queueMicrotask structuredClone parseInt parseFloat
            isNaN isFinite encodeURIComponent decodeURIComponent alert
            localStorage sessionStorage navigator location history
        }
    }
    defWords {function class}
    defPatterns {
        {\m(?:const|let|var)[ \t]+([A-Za-z_$][\w$]*)[ \t]*=}
        {^[ \t]*(?:(?:async|static|get|set)[ \t]+)*(?!(?:if|for|while|switch|catch|function|return|with)\M)([A-Za-z_$][\w$]*)[ \t]*\([^()\n]*\)[ \t]*\{}
        {\m([A-Za-z_$][\w$]*)[ \t]*:[ \t]*(?:async[ \t]+)?function\M}
    }
    capType  type
    rainbow  1
    sub      { string {{^`} interp {\$\{[^\}\n]*\}?}} }
    runners {
        {name node label Node.js exe {node} args {%O %F %A}
         version {--version} versionRe {v([0-9.]+)}
         searchHint "node (PATH ou nvm)"
         optsHint "--enable-source-maps   --input-type=module   --max-old-space-size=4096"}
    }
    errPatterns {{%F:([0-9]+)(?::([0-9]+))?}}
    infoRe {^\s+at (?:node:|.*\(node:)|^Node\.js v[0-9]}
    linters {
        {name node label "node --check" exe {node} args {--check %F}
         errPatterns {{%F:([0-9]+)}}}
    }
    formatters {
        {name prettier label prettier exe {prettier} args {%F} output stdout}
    }
}
# tclint-enable line-length

qc::template javascript "Programa (Node.js)" {// Node.js @VERSION@
const fs = require('fs');

function main(args) {
  console.log(`Olá! argumentos: ${args.join(' ')}`);
}

main(process.argv.slice(2));
}

namespace eval qc::lang::javascript {}

# Fora do PATH (ex.: aberto pelo menu do sistema): versão mais nova no nvm.
proc qc::lang::javascript::findExe {rn} {
    if {[dict get $rn name] ne "node" || [auto_execok node] ne ""} {return ""}
    set best ""
    set h [::qc::homeDir]
    foreach d [concat [glob -nocomplain -directory [file join $h .nvm versions node] *] \
            [glob -nocomplain -directory [file join $h .config nvm versions node] *]] {
        set exe [file join $d bin node]
        if {[file executable $exe]} {
            set v [string trimleft [file tail $d] v]
            if {$best eq "" || [package vcompare $v [lindex $best 0]] > 0} {
                set best [list $v $exe]
            }
        }
    }
    return [lindex $best 1]
}
