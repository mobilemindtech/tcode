# Groovy/Grails em projetos Gradle -- classes das dependências e do próprio
# projeto no autocompletar, com import automático, e Alt+Enter para
# importar o nome no cursor. Feito para Grails 7+/Gradle 8+ (vale para
# qualquer projeto Groovy com Gradle).
#
# Sem servidor de linguagem: o próprio Gradle do projeto (gradlew, ou gradle
# no PATH, com o .tcode-env) roda uma vez com um init script que grava
#   - os jars do testCompileClasspath (ou compileClasspath) de cada
#     subprojeto, só as dependências externas;
#   - as classes públicas de primeiro nível desses jars e da biblioteca do
#     Java (java.*, javax.*, org.w3c.*, org.xml.*), lidas pelo cabeçalho dos
#     .class.
# O resultado fica em ~/.cache/qconsole/gradle/<projeto>-<crc>/ e só é
# refeito quando settings.gradle, build.gradle (raiz e subprojetos),
# gradle.properties ou gradle/libs.versions.toml mudam, ou pelo menu
# Linguagem > Recarregar classpath do Gradle. Enquanto o Gradle roda, vale
# o índice anterior.
#
# As classes do projeto saem dos .groovy/.java da árvore (nome do arquivo +
# linha package), relidos a cada 15 s de uso, só os que mudaram.
#
# Depois do índice, uma segunda execução do Gradle baixa os -sources.jar das
# dependências (documentação e F12; ver lang/groovy-members.tcl).

namespace eval qc::gradle {
    variable G ;# G(<raiz>,state|stamp|failed|checked|cls|jars): índice das dependências
    array set G {}
    variable S ;# S(<raiz>,t|files|cls): classes do projeto
    array set S {}
    variable skipDirs {build out target bin node_modules}
    variable defaultPkgs {java.lang java.util java.io java.net groovy.lang groovy.util}
    variable maxItems 4000
    variable format 4 ;# muda quando o init script passa a gravar outra coisa

    variable initScript {// Gerado pelo tcode (qconsole): classpath e classes para o autocompletar.
import java.nio.file.FileSystems
import java.nio.file.Files
import java.util.zip.ZipFile
import org.gradle.api.artifacts.component.ModuleComponentIdentifier
import org.gradle.api.artifacts.result.ResolvedArtifactResult
import org.gradle.jvm.JvmLibrary
import org.gradle.language.base.artifact.SourcesArtifact

def tcodeOut = new File(gradle.startParameter.projectProperties['tcodeOut'])
def tcodeCache = gradle.startParameter.projectProperties['tcodeCache']

allprojects { p ->
    p.tasks.register('tcodeClasspath') {
        def cfg = ['testCompileClasspath', 'compileClasspath']
            .collect { p.configurations.findByName(it) }
            .find { it != null && it.canBeResolved }
        def files = cfg == null ? null : cfg.incoming.artifactView {
            lenient = true
            componentFilter { it instanceof ModuleComponentIdentifier }
        }.files
        def out = new File(tcodeOut, 'cp' + p.path.replaceAll('[^A-Za-z0-9]', '_') + '.txt')
        outputs.upToDateWhen { false }
        doLast {
            out.text = files == null ? '' : files.files*.absolutePath.join('\n')
        }
    }
    // fontes (-sources.jar) das dependências: jar <tab> fontes
    p.tasks.register('tcodeSources') {
        def cfg = ['testCompileClasspath', 'compileClasspath']
            .collect { p.configurations.findByName(it) }
            .find { it != null && it.canBeResolved }
        def arts = cfg == null ? null : cfg.incoming.artifactView {
            lenient = true
            componentFilter { it instanceof ModuleComponentIdentifier }
        }.artifacts
        def deps = p.dependencies
        def out = new File(tcodeOut, 'src' + p.path.replaceAll('[^A-Za-z0-9]', '_') + '.txt')
        outputs.upToDateWhen { false }
        doLast {
            def sb = new StringBuilder()
            if (arts != null) {
                def byId = [:]
                arts.artifacts.each { byId[it.id.componentIdentifier] = it.file }
                if (byId) {
                    def res = deps.createArtifactResolutionQuery().forComponents(byId.keySet())
                        .withArtifacts(JvmLibrary, SourcesArtifact).execute()
                    res.resolvedComponents.each { c ->
                        c.getArtifacts(SourcesArtifact).each { a ->
                            if (a instanceof ResolvedArtifactResult && byId[c.id] != null) {
                                sb << byId[c.id].absolutePath << '\t' << a.file.absolutePath << '\n'
                            }
                        }
                    }
                }
            }
            out.text = sb.toString()
        }
    }
}

rootProject {
    def paths = allprojects.collect { it.path == ':' ? ':tcodeClasspath' : it.path + ':tcodeClasspath' }
    // módulos deste build: caminho <tab> pasta
    def mods = allprojects.collect { it.path + '\t' + it.projectDir.absolutePath }
    def srcPaths = allprojects.collect { it.path == ':' ? ':tcodeSources' : it.path + ':tcodeSources' }
    tasks.register('tcodeSourcesIndex') {
        dependsOn srcPaths
        outputs.upToDateWhen { false }
        doLast {
            def lines = new LinkedHashSet<String>()
            tcodeOut.listFiles().findAll { it.name.startsWith('src') }.sort { it.name }.each { f ->
                f.text.readLines().each { if (it) lines << 'S\t' + it }
            }
            def tmp = new File(tcodeOut, 'sources.tmp')
            tmp.setText(lines.join('\n') + '\n', 'UTF-8')
            tmp.renameTo(new File(tcodeOut, 'sources.txt'))
        }
    }
    tasks.register('tcodeIndex') {
        dependsOn paths
        outputs.upToDateWhen { false }
        doLast {
            // acesso: 0 = não público/sintético; senão c, i (interface), e, a
            def kindOf = { InputStream ins ->
                def d = new DataInputStream(new BufferedInputStream(ins))
                if (d.readInt() != (int) 0xCAFEBABEL) return null
                d.readUnsignedShort(); d.readUnsignedShort()
                int n = d.readUnsignedShort()
                for (int i = 1; i < n; i++) {
                    int tag = d.readUnsignedByte()
                    switch (tag) {
                        case 1: d.skipBytes(d.readUnsignedShort()); break
                        case 5: case 6: d.skipBytes(8); i++; break
                        case 7: case 8: case 16: case 19: case 20: d.skipBytes(2); break
                        case 15: d.skipBytes(3); break
                        case 3: case 4: case 9: case 10: case 11: case 12: case 17: case 18:
                            d.skipBytes(4); break
                        default: return null
                    }
                }
                int acc = d.readUnsignedShort()
                if ((acc & 0x0001) == 0 || (acc & 0x9000) != 0) return null
                (acc & 0x2000) ? 'a' : (acc & 0x4000) ? 'e' : (acc & 0x0200) ? 'i' : 'c'
            }
            def wanted = { String name ->
                name.endsWith('.class') && !name.contains('$') && !name.startsWith('META-INF/') &&
                    !name.endsWith('module-info.class') && !name.endsWith('package-info.class')
            }
            def jars = new LinkedHashSet<String>()
            tcodeOut.listFiles().findAll { it.name.startsWith('cp') }.sort { it.name }.each { f ->
                f.text.readLines().each { if (it) jars << it }
            }
            def seen = new HashSet<String>()
            def sb = new StringBuilder()
            mods.each { sb << 'M\t' << it << '\n' }
            int j = 0
            jars.each { path ->
                def f = new File(path)
                if (!f.isFile() || !path.endsWith('.jar')) return
                sb << 'J\t' << path << '\n'
                try {
                    new ZipFile(f).withCloseable { z ->
                        // módulos de extensão do Groovy (métodos acrescentados a outras classes)
                        ['META-INF/groovy/org.codehaus.groovy.runtime.ExtensionModule',
                         'META-INF/services/org.codehaus.groovy.runtime.ExtensionModule'].each { en ->
                            def me = z.getEntry(en)
                            if (me == null) return
                            def props = new Properties()
                            z.getInputStream(me).withCloseable { props.load(it) }
                            [extensionClasses: 'i', staticExtensionClasses: 's'].each { key, t ->
                                (props.getProperty(key) ?: '').split(',')*.trim().findAll().each {
                                    sb << 'X\t' << t << '\t' << it << '\n'
                                }
                            }
                        }
                        z.entries().each { e ->
                            if (!wanted(e.name)) return
                            def fqn = e.name[0..-7].replace('/', '.')
                            if (!seen.add(fqn)) return
                            def k = null
                            try { z.getInputStream(e).withCloseable { k = kindOf(it) } } catch (ex) {}
                            if (k) sb << 'C\t' << fqn << '\t' << k << '\t' << j << '\n'
                        }
                    }
                } catch (ex) {}
                j++
            }
            // biblioteca do Java: classes no índice e, uma vez por versão, num
            // jar no cache (para ler os membros sem o JVM)
            try {
                def fs = FileSystems.getFileSystem(URI.create('jrt:/'))
                def jdkJar = tcodeCache ?
                    new File(tcodeCache, 'jdk-' + System.getProperty('java.version') + '.jar') : null
                def jdkTmp = jdkJar == null ? null : new File(jdkJar.path + '.tmp')
                def zout = (jdkJar != null && !jdkJar.isFile()) ?
                    new java.util.zip.ZipOutputStream(new FileOutputStream(jdkTmp)) : null
                Files.newDirectoryStream(fs.getPath('/modules')).each { mod ->
                    if (!mod.fileName.toString().startsWith('java.')) return
                    Files.walk(mod).each { pth ->
                        def rel = mod.relativize(pth).toString()
                        if (!rel.endsWith('.class') || !(rel ==~ /(java|javax|org\/w3c|org\/xml)\/.*/)) return
                        if (zout != null) {
                            zout.putNextEntry(new java.util.zip.ZipEntry(rel))
                            Files.copy(pth, zout)
                            zout.closeEntry()
                        }
                        if (!wanted(rel)) return
                        def fqn = rel[0..-7].replace('/', '.')
                        if (!seen.add(fqn)) return
                        def k = null
                        try { Files.newInputStream(pth).withCloseable { k = kindOf(it) } } catch (ex) {}
                        if (k) sb << 'C\t' << fqn << '\t' << k << '\t-1\n'
                    }
                }
                if (zout != null) {
                    zout.close()
                    jdkTmp.renameTo(jdkJar)
                }
                if (jdkJar != null && jdkJar.isFile()) sb.insert(0, 'K\t' + jdkJar.path + '\n')
                def srcZip = new File(System.getProperty('java.home'), 'lib/src.zip')
                if (srcZip.isFile()) sb.insert(0, 'KS\t' + srcZip.path + '\n')
            } catch (ex) {}
            def tmp = new File(tcodeOut, 'classes.tmp')
            tmp.setText(sb.toString(), 'UTF-8')
            tmp.renameTo(new File(tcodeOut, 'classes.txt'))
        }
    }
}
}
}

# --- raiz e cache -------------------------------------------------------------

# Raiz do build Gradle que contém dir (settings.gradle, senão o build.gradle
# mais próximo), ou "".
proc qc::gradle::root {dir} {
    foreach names {{settings.gradle settings.gradle.kts} {build.gradle build.gradle.kts}} {
        set f [::qc::findUp $dir $names]
        if {$f ne ""} {return [file dirname $f]}
    }
    return ""
}

proc qc::gradle::currentRoot {} {
    if {$::qc::file eq ""} {return ""}
    return [root [file dirname [file normalize $::qc::file]]]
}

# ~/.cache/qconsole (ou $XDG_CACHE_HOME/qconsole).
proc qc::gradle::cacheBase {} {
    if {[info exists ::env(XDG_CACHE_HOME)] && $::env(XDG_CACHE_HOME) ne ""} {
        return [file join $::env(XDG_CACHE_HOME) qconsole]
    }
    return [file join [::qc::homeDir] .cache qconsole]
}

proc qc::gradle::cacheDir {root} {
    # tclint-disable-next-line command-args
    set id [format %08x [zlib crc32 [encoding convertto utf-8 $root]]]
    set d [file join [cacheBase] gradle "[file tail $root]-$id"]
    file mkdir $d
    return $d
}

# Arquivos do build que, se mudarem, pedem um novo índice: {caminho mtime ...}.
proc qc::gradle::stamp {root} {
    variable format
    set out [list format $format]
    foreach pat {
        settings.gradle settings.gradle.kts build.gradle build.gradle.kts gradle.properties
        gradle/libs.versions.toml */build.gradle */build.gradle.kts
    } {
        foreach f [lsort [glob -nocomplain -directory $root -types f $pat]] {
            if {[catch {file mtime $f} mt]} {continue}
            lappend out [string range $f [string length $root]+1 end] $mt
        }
    }
    return $out
}

# Comando do Gradle: gradlew do projeto, senão gradle no PATH (com o
# .tcode-env da raiz).
proc qc::gradle::exe {root} {
    if {$::tcl_platform(platform) eq "windows"} {
        set w [file join $root gradlew.bat]
        if {[file isfile $w]} {return [list cmd /c $w]}
    } else {
        set w [file join $root gradlew]
        if {[file isfile $w]} {
            return [expr {[file executable $w] ? [list $w] : [list sh $w]}]
        }
    }
    set g [::qc::withEnv $root {auto_execok gradle}]
    return $g
}

# Prepara o índice de root: lê o cache e, se o build mudou, roda o Gradle
# em segundo plano. Barato quando nada mudou (confere a cada 5 s).
proc qc::gradle::ensure {root} {
    variable G
    if {![info exists G($root,state)]} {
        array set G [list $root,state idle $root,stamp "" $root,failed "" \
            $root,cls [dict create] $root,where [dict create] $root,jars {} \
            $root,jdk "" $root,ext {} $root,jdksrc "" $root,srcjar [dict create] \
            $root,sstamp "" $root,sfailed ""]
        loadCache $root
        loadSources $root
    }
    if {$G($root,state) eq "running"} {return}
    set now [clock seconds]
    if {[info exists G($root,checked)] && $now - $G($root,checked) < 5} {return}
    set G($root,checked) $now
    set st [stamp $root]
    if {$st ne $G($root,stamp) && $st ne $G($root,failed)} {
        refresh $root $st
    } elseif {$st eq $G($root,stamp) && $st ne $G($root,sstamp) && $st ne $G($root,sfailed)} {
        refreshSources $root $st
    }
}

# Segunda etapa, depois do índice: baixa os -sources.jar (pode demorar).
proc qc::gradle::refreshSources {root st} {
    variable G
    set dir [cacheDir $root]
    set out [file join $dir run]
    set init [file join $dir tcode-init.gradle]
    set exe [exe $root]
    if {![llength $exe] || ![file isfile $init]} {
        set G($root,sfailed) $st
        return
    }
    file mkdir $out
    set G($root,state) running
    set ::qc::status "Gradle: baixando os fontes das dependências de [file tail $root] (em segundo plano)…"
    ::qc::toolExec [list {*}$exe -q --console=plain --no-configuration-cache \
        -I $init -PtcodeOut=$out tcodeSourcesIndex] $root [list qc::gradle::sourcesDone $root $st]
}

proc qc::gradle::sourcesDone {root st code out err} {
    variable G
    set G($root,state) idle
    set dir [cacheDir $root]
    set f [file join $dir run sources.txt]
    catch {::qc::writeFile [file join $dir gradle-sources.log] "$out\n$err"}
    if {$code ne "0" || ![file isfile $f]} {
        set G($root,sfailed) $st
        set ::qc::status "Gradle: não foi possível baixar os fontes das dependências\
            (detalhes: [file join $dir gradle-sources.log])"
        return
    }
    file rename -force $f [file join $dir sources.txt]
    ::qc::writeFile [file join $dir sstamp] $st
    loadSources $root
    set ::qc::status "Gradle: fontes de [dict size $G($root,srcjar)] dependências prontos ([file tail $root])"
}

# dir: pasta do índice (padrão: a do projeto Gradle; ver lang/scheme-kawa.tcl).
proc qc::gradle::loadSources {root {dir ""}} {
    variable G
    if {$dir eq ""} {set dir [cacheDir $root]}
    set f [file join $dir sources.txt]
    set sf [file join $dir sstamp]
    if {![file isfile $f] || ![file isfile $sf]} {return}
    if {[catch {::qc::readFile $f} data] || [catch {::qc::readFile $sf} st]} {return}
    set m [dict create]
    foreach line [split $data \n] {
        set p [split $line \t]
        if {[lindex $p 0] eq "S"} {dict set m [lindex $p 1] [lindex $p 2]}
    }
    set G($root,srcjar) $m
    set G($root,sstamp) [string trim $st]
}

proc qc::gradle::refresh {root st} {
    variable G
    variable initScript
    set dir [cacheDir $root]
    set out [file join $dir run]
    file delete -force $out
    file mkdir $out
    set init [file join $dir tcode-init.gradle]
    ::qc::writeFile $init $initScript
    set exe [exe $root]
    if {![llength $exe]} {
        set G($root,failed) $st
        set ::qc::status "Gradle não encontrado (nem gradlew em [file tail $root], nem gradle no PATH)"
        return
    }
    set G($root,state) running
    set ::qc::status "Gradle: lendo as dependências de [file tail $root] (em segundo plano)…"
    ::qc::toolExec [list {*}$exe -q --console=plain --no-configuration-cache \
        -I $init -PtcodeOut=$out -PtcodeCache=[file dirname $dir] tcodeIndex] $root [list qc::gradle::done $root $st]
}

proc qc::gradle::done {root st code out err} {
    variable G
    set G($root,state) idle
    set dir [cacheDir $root]
    set idx [file join $dir run classes.txt]
    set log [file join $dir gradle.log]
    catch {::qc::writeFile $log "$out\n$err"}
    if {$code ne "0" || ![file isfile $idx]} {
        set G($root,failed) $st
        set msg ""
        foreach l [split "$err\n$out" \n] {
            if {[string trim $l] ne "" && ![string match {*FAILURE*} $l]} {set msg [string trim $l]; break}
        }
        set ::qc::status "Gradle falhou em [file tail $root]: $msg (detalhes: $log)"
        return
    }
    file rename -force $idx [file join $dir classes.txt]
    ::qc::writeFile [file join $dir stamp] $st
    loadCache $root
    set ::qc::status "Gradle: [dict size $G($root,cls)] nomes de classes de\
        [llength $G($root,jars)] jars indexados ([file tail $root])"
    # em seguida, os fontes das dependências
    unset -nocomplain G($root,checked)
    # tclint-disable-next-line command-args
    after 100 [list qc::gradle::ensure $root]
}

proc qc::gradle::loadCache {root {dir ""}} {
    variable G
    if {$dir eq ""} {set dir [cacheDir $root]}
    set f [file join $dir classes.txt]
    set sf [file join $dir stamp]
    if {![file isfile $f] || ![file isfile $sf]} {return}
    if {[catch {::qc::readFile $f} data] || [catch {::qc::readFile $sf} st]} {return}
    set cls [dict create]
    set where [dict create]
    set jars {}
    set mods {}
    set ext {}
    set jdk ""
    foreach line [split $data \n] {
        set p [split $line \t]
        switch -- [lindex $p 0] {
            J {lappend jars [lindex $p 1]}
            M {lappend mods [lindex $p 1] [lindex $p 2]}
            C {
                lassign $p - fqn kind jar
                dict lappend cls [regsub {^.*\.} $fqn {}] [list $fqn $kind $jar]
                dict set where $fqn $jar
            }
            K {set jdk [lindex $p 1]}
            KS {set G($root,jdksrc) [lindex $p 1]}
            X {lappend ext [lindex $p 1] [lindex $p 2]}
        }
    }
    set G($root,cls) $cls
    set G($root,where) $where
    set G($root,jars) $jars
    set G($root,mods) $mods
    set G($root,jdk) $jdk
    set G($root,ext) $ext
    # jars que sumiram (cache do Gradle limpo): o índice ainda serve para os
    # nomes, mas é refeito
    set G($root,stamp) [expr {[missingJars $jars] ? "" : [string trim $st]}]
    if {[info commands ::qc::jvm::reset] ne ""} {::qc::jvm::reset $root}
}

proc qc::gradle::missingJars {jars} {
    foreach j $jars {
        if {![file isfile $j]} {return 1}
    }
    return 0
}

# --- verificação com o classpath do projeto -----------------------------------

# Jars para compilar um arquivo de dir: os do módulo dele ou, sem essa lista,
# os de todos os módulos. Vazio se o índice não existe ou está incompleto.
proc qc::gradle::compileJars {root dir} {
    variable G
    if {![info exists G($root,mods)] || ![llength $G($root,mods)]} {return {}}
    set jars $G($root,jars)
    # o módulo mais interno que contém dir
    set best ""
    set id ""
    foreach {path mdir} $G($root,mods) {
        if {[string length $mdir] > [string length $best]
            && ($dir eq $mdir || [string first $mdir/ $dir] == 0)} {
            set best $mdir
            set id [regsub -all {[^A-Za-z0-9]} $path _]
        }
    }
    if {$best ne ""} {
        set f [file join [cacheDir $root] run cp$id.txt]
        if {[file isfile $f] && ![catch {::qc::readFile $f} data]} {
            set l [lsearch -all -inline -not -exact [split [string trim $data] \n] ""]
            if {[llength $l]} {set jars $l}
        }
    }
    if {[missingJars $jars]} {
        # limpo com o editor aberto: refaz o índice
        set G($root,stamp) ""
        # refaz o índice já, sem esperar o intervalo do ensure
        unset -nocomplain G($root,checked)
        return {}
    }
    return $jars
}

# Classes compiladas de cada módulo e, depois delas, os fontes (o groovyc
# compila a partir deles o que ainda não foi compilado pelo Gradle).
# Os módulos vêm do Gradle: uma pasta com build.gradle pode ser de outro build.
proc qc::gradle::moduleDirs {root} {
    variable G
    set classes {}
    set sources {}
    foreach {- m} $G($root,mods) {
        foreach d {
            build/classes/groovy/main build/classes/java/main build/resources/main
            build/classes/groovy/test build/classes/java/test
        } {
            if {[file isdirectory [file join $m $d]]} {lappend classes [file join $m $d]}
        }
        foreach d {src/main/groovy src/main/java src/test/groovy} {
            if {[file isdirectory [file join $m $d]]} {lappend sources [file join $m $d]}
        }
        foreach d [lsort [glob -nocomplain -directory $m -types d grails-app/*]] {
            if {[file tail $d] ni {assets conf i18n migrations views}} {lappend sources $d}
        }
    }
    return [concat $classes $sources]
}

# Sem o classpath, só a sintaxe: os "unable to resolve class" seriam falsos.
set qc::gradle::syntaxScript {
def cu = new org.codehaus.groovy.control.CompilationUnit()
cu.addSource(new File(args[0]))
try {
    cu.compile(org.codehaus.groovy.control.Phases.CONVERSION)
} catch (org.codehaus.groovy.control.CompilationFailedException e) {
    System.err.println(e.message)
    System.exit(1)
}
}

# Hook command: o groovyc de um arquivo de projeto Gradle usa as dependências
# e os módulos do projeto, e o Groovy do projeto em vez do instalado.
proc qc::lang::groovy::command {kind t cmd path wd} {
    if {$kind ne "tool" || [dict get $t name] ne "groovyc" || $::qc::file eq ""} {return $cmd}
    set root [::qc::gradle::root $wd]
    set i [lsearch -exact $cmd -d]
    if {$root eq "" || $i < 1} {return $cmd}
    ::qc::gradle::ensure $root
    set jars [::qc::gradle::compileJars $root $wd]
    set exe [lrange $cmd 0 $i-1]
    if {![llength $jars]} {
        # tenta de novo o índice (ex.: jars que acabaram de sumir)
        ::qc::gradle::ensure $root
        set g [file join [file dirname [lindex $exe 0]] groovy]
        if {![file executable $g]} {return $cmd}
        # "nenhum problema" aqui não quer dizer que o arquivo compila
        catch {dict set ::qc::LT(tool) label "só sintaxe: classpath do Gradle indisponível"}
        if {[info exists ::qc::LT(save)] && !$::qc::LT(save)} {
            ::qc::conAppend "Classpath do Gradle indisponível (em atualização?): só a sintaxe é verificada.\n" info
        }
        return [list $g -e $::qc::gradle::syntaxScript $path]
    }
    set sep [expr {$::tcl_platform(platform) eq "windows" ? ";" : ":"}]
    set cp [join [concat [::qc::gradle::moduleDirs $root] $jars] $sep]
    set rest [lrange $cmd $i end]
    # -cp das opções de execução: na frente do classpath do projeto
    foreach o {-cp -classpath --classpath} {
        set k [lsearch -exact $rest $o]
        if {$k >= 0} {
            set cp [lindex $rest $k+1]$sep$cp
            set rest [lreplace $rest $k $k+1]
        }
    }
    set java [::qc::withEnv $wd {auto_execok java}]
    if {$java ne "" && [lsearch -regexp $jars {/groovy-[0-9][^/]*\.jar$}] >= 0} {
        set exe [list {*}$java -cp [join $jars $sep] org.codehaus.groovy.tools.FileSystemCompiler]
    }
    return [list {*}$exe -cp $cp {*}$rest]
}

# Linguagem > Recarregar classpath do Gradle.
proc qc::gradle::reloadCurrent {} {
    variable G
    variable S
    set root [currentRoot]
    if {$root eq "" && $::qc::lang eq "scheme-kawa" && [info commands ::qc::kawa::reloadCurrent] ne ""} {
        # Kawa fora de um projeto Gradle (lang/scheme-kawa.tcl)
        ::qc::kawa::reloadCurrent
        return
    }
    if {$root eq ""} {
        set ::qc::status "O arquivo atual não está num projeto Gradle"
        return
    }
    if {[info exists G($root,state)] && $G($root,state) eq "running"} {
        set ::qc::status "O Gradle já está lendo as dependências de [file tail $root]"
        return
    }
    ensure $root
    set G($root,sstamp) ""
    set G($root,sfailed) ""
    if {$G($root,state) ne "running"} {refresh $root [stamp $root]}
    unset -nocomplain S($root,t)
}

# --- classes do projeto -------------------------------------------------------

# dict nome curto -> {{fqn P ""} ...} dos .groovy/.java com package.
proc qc::gradle::srcClasses {root} {
    variable S
    variable skipDirs
    set now [clock milliseconds]
    if {[info exists S($root,t)] && $now - $S($root,t) < 15000} {return $S($root,cls)}
    set S($root,t) $now
    set old [expr {[info exists S($root,files)] ? $S($root,files) : {}}]
    set new [dict create]
    set dirs [list $root]
    set n 0
    while {[llength $dirs] && $n < 20000} {
        set dirs [lassign $dirs d]
        foreach p [glob -nocomplain -directory $d -types d *] {
            if {[file tail $p] ni $skipDirs} {lappend dirs $p}
        }
        foreach p [glob -nocomplain -directory $d -types f *.groovy *.java] {
            incr n
            if {[catch {file mtime $p} mt]} {continue}
            if {[dict exists $old $p] && [lindex [dict get $old $p] 0] == $mt} {
                dict set new $p [dict get $old $p]
                continue
            }
            set pkg ""
            catch {
                set ch [open $p r]
                ::qc::setEncoding $ch
                set head [read $ch 8192]
                close $ch
                regexp -line {^[ \t]*package[ \t]+([[:alnum:]_.]+)} $head -> pkg
            }
            dict set new $p [list $mt $pkg]
        }
    }
    set cls [dict create]
    set by [dict create]
    dict for {p v} $new {
        set pkg [lindex $v 1]
        set short [file rootname [file tail $p]]
        if {$pkg eq "" || ![regexp {^[A-Z][[:alnum:]_]*$} $short]} {continue}
        dict lappend cls $short [list $pkg.$short P ""]
        dict set by $pkg.$short $p
    }
    set S($root,files) $new
    set S($root,cls) $cls
    set S($root,byFqn) $by
    return $cls
}

# Arquivo-fonte do projeto com a classe fqn ("" se não houver). O arquivo
# atual vale mesmo antes da próxima varredura.
proc qc::gradle::srcFile {root fqn} {
    variable S
    set f $::qc::file
    if {[regexp {\.(?:groovy|java)$} $f]} {
        set short [file rootname [file tail $f]]
        if {$fqn eq $short || [string match *.$short $fqn]} {
            set pkg ""
            regexp -line {^[ \t]*package[ \t]+([[:alnum:]_.]+)} [$::qc::ed get 1.0 300.0] -> pkg
            if {$fqn eq ($pkg eq "" ? $short : "$pkg.$short")} {return [file normalize $f]}
        }
    }
    srcClasses $root
    if {[dict exists $S($root,byFqn) $fqn]} {return [dict get $S($root,byFqn) $fqn]}
    return ""
}

# --- imports ------------------------------------------------------------------

# {pacote explícitos curingas} do texto: explícitos = dict nome visível ->
# fqn (com "as", o apelido); curingas = pacotes de "import x.y.*".
proc qc::gradle::fileImports {text} {
    set pkg ""
    regexp -line {^[ \t]*package[ \t]+([[:alnum:]_.]+)} $text -> pkg
    set exp [dict create]
    set wild {}
    # tclint-disable-next-line line-length
    set re {^[ \t]*import[ \t]+(static[ \t]+)?([[:alnum:]_]+(?:\.[[:alnum:]_]+)*(?:\.\*)?)(?:[ \t]+as[ \t]+([[:alnum:]_]+))?}
    foreach {- st name alias} [regexp -all -inline -line -- $re $text] {
        if {$st ne ""} {continue}
        if {[string match *.\\* $name]} {
            lappend wild [string range $name 0 end-2]
            continue
        }
        dict set exp [expr {$alias ne "" ? $alias : [regsub {^.*\.} $name {}]}] $name
    }
    return [list $pkg $exp $wild]
}

# 1 = o nome curto de fqn já se refere a ele; -1 = outra classe com o mesmo
# nome já foi importada; 0 = precisa de import.
proc qc::gradle::visible {imp fqn} {
    variable defaultPkgs
    lassign $imp pkg exp wild
    set short [regsub {^.*\.} $fqn {}]
    set p [regsub {\.[^.]*$} $fqn {}]
    if {[dict exists $exp $short]} {
        return [expr {[dict get $exp $short] eq $fqn ? 1 : -1}]
    }
    if {
        $p eq $pkg || $p in $wild || $p in $defaultPkgs
        || $fqn in {java.math.BigDecimal java.math.BigInteger}
    } {
        return 1
    }
    return 0
}

# Ordem entre classes de mesmo nome: projeto, Java/Groovy/Grails, o resto,
# pacotes internos; -1 = fora (cópias embutidas: groovyjarjar*, shaded...).
proc qc::gradle::rank {it} {
    lassign $it fqn kind jar
    if {$kind eq "P"} {return 0}
    if {[regexp {^groovyjarjar|(?:^|\.)(?:shaded|repackaged|relocated)\.} $fqn]} {return -1}
    if {[regexp {\.(?:internal|impl)\.} $fqn]} {return 3}
    if {[regexp {^(?:java|javax|groovy|grails|org\.grails|org\.apache\.groovy)\.} $fqn]} {return 1}
    return 2
}

# Classes cujo nome curto casa com pat (glob): {nome {{fqn tipo jar} ...} ...},
# por nome; no máximo maxItems.
proc qc::gradle::candidates {root pat} {
    variable G
    variable maxItems
    set all [dict filter [srcClasses $root] key $pat]
    dict for {short items} [dict filter $G($root,cls) key $pat] {
        dict lappend all $short {*}$items
    }
    set out {}
    set n 0
    foreach short [lsort [dict keys $all]] {
        set items {}
        set seen {}
        foreach it [dict get $all $short] {
            if {[dict exists $seen [lindex $it 0]]} {continue}
            dict set seen [lindex $it 0] 1
            set r [rank $it]
            if {$r >= 0} {lappend items [list $r {*}$it]}
        }
        if {![llength $items]} {continue}
        set items [lmap x [lsort -integer -index 0 [lsort -index 1 $items]] {lrange $x 1 end}]
        lappend out $short $items
        if {[incr n [llength $items]] >= $maxItems} {break}
    }
    return $out
}

# Acrescenta "import fqn" ao editor atual, em ordem entre os imports que
# houver; sem nenhum, depois do package (ou no começo).
proc qc::gradle::addImport {fqn} {
    set ed $::qc::ed
    set text [$ed get 1.0 end-1c]
    set short [regsub {^.*\.} $fqn {}]
    switch -- [visible [fileImports $text] $fqn] {
        1 {return}
        -1 {error "Já há outra classe $short importada"}
    }
    set lines [split $text \n]
    set i 0
    set pkgLine 0
    set imps {}
    set statics {}
    foreach l $lines {
        incr i
        if {[regexp {^[ \t]*package[ \t]} $l]} {
            set pkgLine $i
        } elseif {[regexp {^[ \t]*import[ \t]+static[ \t]} $l]} {
            lappend statics $i
        } elseif {[regexp {^[ \t]*import[ \t]+([[:alnum:]_.*]+)} $l -> n]} {
            lappend imps $i $n
        }
    }
    if {[llength $imps]} {
        set at ""
        foreach {ln n} $imps {
            if {$at eq "" && [string compare $n $fqn] > 0} {set at $ln}
            set last $ln
        }
        if {$at eq ""} {set at [expr {$last + 1}]}
        $ed insert $at.0 "import $fqn\n"
    } elseif {[llength $statics]} {
        $ed insert [lindex $statics 0].0 "import $fqn\n\n"
    } elseif {$pkgLine} {
        set txt "\n\nimport $fqn"
        if {[string trim [lindex $lines $pkgLine]] ne ""} {append txt \n}
        $ed insert "$pkgLine.0 lineend" $txt
    } else {
        set at [expr {[string match "#!*" [lindex $lines 0]] ? 2 : 1}]
        set txt "import $fqn\n"
        if {[string trim [lindex $lines $at-1]] ne ""} {append txt \n}
        $ed insert $at.0 $txt
    }
    set ::qc::status "import $fqn"
}

# --- ganchos da linguagem Groovy ----------------------------------------------

# Ao ativar uma aba Groovy de um projeto Gradle, já prepara o índice.
proc qc::lang::groovy::tabActive {} {
    set root [::qc::gradle::currentRoot]
    if {$root ne ""} {::qc::gradle::ensure $root}
}

# Classes (nome começando por maiúscula): as já visíveis no arquivo entram
# como estão; as outras com o pacote no rótulo e o import ao aceitar.
# Com minúscula, os membros da própria classe (lang/groovy-members.tcl).
proc qc::lang::groovy::acMore {prefix} {
    set root [::qc::gradle::currentRoot]
    if {$root eq "" || $prefix eq ""} {return {}}
    ::qc::gradle::ensure $root
    if {![string is upper [string index $prefix 0]]} {
        # nome começando por minúscula: membros da própria classe
        if {[info commands ::qc::jvm::bareItems] eq ""} {return {}}
        return [::qc::jvm::bareItems $root $prefix]
    }
    set imp [::qc::gradle::fileImports [$::qc::ed get 1.0 end-1c]]
    set pat [string map {\\ \\\\ * \\* ? \\? [ \\[ ] \\]} $prefix]*
    set out {}
    foreach {short items} [::qc::gradle::candidates $root $pat] {
        foreach it $items {
            set fqn [lindex $it 0]
            switch -- [::qc::gradle::visible $imp $fqn] {
                1 {lappend out [list $short $short ""]}
                0 {
                    set pkg [regsub {\.[^.]*$} $fqn {}]
                    lappend out [list "$short  ($pkg)" $short \
                        [list ::qc::gradle::addImport $fqn]]
                }
            }
        }
    }
    return $out
}

# Alt+Enter: importa a classe com o nome no cursor (com várias, um menu).
proc qc::lang::groovy::importName {word at} {
    set root [::qc::gradle::currentRoot]
    if {$root eq ""} {error "Import automático: o arquivo não está num projeto Gradle"}
    ::qc::gradle::ensure $root
    set imp [::qc::gradle::fileImports [$::qc::ed get 1.0 end-1c]]
    set pat [string map {\\ \\\\ * \\* ? \\? [ \\[ ] \\]} $word]
    set fqns {}
    foreach {short items} [::qc::gradle::candidates $root $pat] {
        foreach it $items {
            set fqn [lindex $it 0]
            switch -- [::qc::gradle::visible $imp $fqn] {
                1 {set ::qc::status "$word já está visível ($fqn)"; return}
                -1 {
                    set ::qc::status "Já há outra classe $word importada:\
                        [dict get [lindex $imp 1] $word]"
                    return
                }
            }
            lappend fqns $fqn
        }
    }
    if {![llength $fqns]} {
        if {$::qc::gradle::G($root,state) eq "running"} {
            set ::qc::status "O Gradle ainda está lendo as dependências; tente de novo em instantes"
        } else {
            set ::qc::status "Classe $word não encontrada no projeto nem nas dependências"
        }
        return
    }
    if {[llength $fqns] == 1} {
        ::qc::atomic [list ::qc::gradle::addImport [lindex $fqns 0]]
        return
    }
    set ed $::qc::ed
    set m .imppop
    destroy $m
    menu $m -tearoff 0
    foreach fqn $fqns {
        $m add command -label $fqn \
            -command [list ::qc::atomic [list ::qc::gradle::addImport $fqn]]
    }
    set bb [$ed bbox $at]
    if {![llength $bb]} {set bb {0 0 0 0}}
    tk_popup $m [expr {[winfo rootx $ed] + [lindex $bb 0]}] \
        [expr {[winfo rooty $ed] + [lindex $bb 1] + [lindex $bb 3]}]
}
