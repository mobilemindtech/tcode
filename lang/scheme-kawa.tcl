# Kawa (Scheme na JVM) -- a API Java no autocompletar, sem servidor de
# linguagem, com as mesmas peças do Groovy (lang/groovy-gradle.tcl e
# lang/groovy-members.tcl: índice de classes, leitura dos .class e
# documentação dos fontes):
#   - "dono:" abre os membros do tipo do dono -- (sb:append ...),
#     (java.lang.Math:max ...) e (Classe:new ...) com os estáticos,
#     ((list 1 2):size), obj:campo; em posição de chamada, só os métodos;
#   - "::" abre os tipos (aliases do Kawa, primitivos, classes importadas);
#     classes com maiúscula (ou "java.util.Arr...") no completar, com
#     (import (class pacote Nome)) automático ao aceitar; Alt+Enter importa
#     o nome no cursor;
#   - dica e F12 em "dono:membro" e em nomes de classe, com o javadoc dos
#     fontes (-sources.jar, src.zip do Java, a árvore do Kawa).
# O tipo do dono sai das anotações (define x ::T ...), (lambda (x ::T) ...),
# (let ((x ::T ...)) ...), dos construtores ((java.util.ArrayList),
# (Classe:new), (make Classe), (as Classe x)), dos retornos dos métodos
# ((sb:toString):length), dos campos de define-simple-class e do "::T" de
# retorno das funções do arquivo.
#
# Classpath: num projeto Gradle (plugin do Kawa ou não), o índice do
# lang/groovy-gradle.tcl. Fora dele, os jars do próprio Kawa (achado como o
# runner), as diretivas do bin/kawa no começo do arquivo
#   ;;> using dep com.google.code.gson:gson:2.11.0
#   ;;> using repo https://repo.example.com/maven2
#   ;;> using classpath lib/extra.jar
# (dependências resolvidas pelo kawa-deps.jar do Kawa, no mesmo cache
# ~/.cache/kawa/deps do bin/kawa) e os jars do CLASSPATH (com o .tcode-env).
# Um programa Java (TcodeIndex.java, rodado pelo java do JAVA_HOME ou do
# PATH, em segundo plano) lê as classes dos jars e da biblioteca do Java
# para ~/.cache/qconsole/kawa/<id>/; depois, os -sources.jar (do ~/.m2, do
# cache do Gradle ou baixados dos repositórios). O índice é refeito quando
# as diretivas, os jars ou o CLASSPATH mudam, ou por Linguagem > Recarregar
# classpath.

namespace eval qc::kawa {
    variable K ;# K(<arquivo>) = {instante cabeçalho raiz}: raiz do arquivo (cache curto)
    array set K {}
    variable R ;# R(<raiz>) = dict kawadir jars deps repos dir: classpath fora do Gradle
    array set R {}
    variable P ;# P(text|items): último texto analisado
    array set P {text "" items {}}
    variable format 1 ;# muda quando o índice passa a gravar outra coisa
    variable prims {boolean byte char short int long float double void}
    # tipos predefinidos do Kawa (LispLanguage.getTypeMap e LangObjType)
    variable types {
        Object java.lang.Object object java.lang.Object dynamic java.lang.Object
        String java.lang.String string java.lang.CharSequence
        istring gnu.lists.IString abstract-string gnu.lists.CharSeq
        constant-string java.lang.CharSequence
        number gnu.math.Numeric quantity gnu.math.Quantity complex gnu.math.Complex
        real gnu.math.RealNum rational gnu.math.RatNum integer gnu.math.IntNum
        DFloNum gnu.math.DFloNum
        symbol gnu.mapping.Symbol simple-symbol gnu.mapping.SimpleSymbol
        namespace gnu.mapping.Namespace keyword gnu.expr.Keyword
        pair gnu.lists.Pair list gnu.lists.LList empty-list gnu.lists.EmptyList
        arglist gnu.lists.LList argvector gnu.mapping.ArgListVector
        vector gnu.lists.FVector gvector gnu.lists.GVector sequence java.util.List
        function gnu.mapping.Procedure procedure gnu.mapping.Procedure
        promise gnu.mapping.Lazy parameter gnu.mapping.LocationProc
        input-port gnu.kawa.io.InPort output-port gnu.kawa.io.OutPort
        string-output-port gnu.kawa.io.CharArrayOutPort
        string-input-port gnu.kawa.io.CharArrayInPort
        record kawa.lang.Record type gnu.bytecode.Type class-type gnu.bytecode.ClassType
        class java.lang.Class regex java.util.regex.Pattern
        document gnu.kawa.xml.KDocument readtable gnu.kawa.lispexpr.ReadTable
        path gnu.kawa.io.Path filepath gnu.kawa.io.FilePath URI gnu.kawa.io.URIPath
        s8vector gnu.lists.S8Vector u8vector gnu.lists.U8Vector
        s16vector gnu.lists.S16Vector u16vector gnu.lists.U16Vector
        s32vector gnu.lists.S32Vector u32vector gnu.lists.U32Vector
        s64vector gnu.lists.S64Vector u64vector gnu.lists.U64Vector
        f32vector gnu.lists.F32Vector f64vector gnu.lists.F64Vector
        bitvector gnu.lists.BitVector
    }
    variable letForms {let let* letrec letrec* fluid-let let-values let*-values}
    variable defForms {
        define define* define-constant define-variable define-private
        define-early-constant define-public
    }
    variable classForms {define-simple-class define-class}
    # tokens do analisador: comentários, strings, caracteres, parênteses,
    # citações e átomos
    variable tokRe [join {
        {;[^\n]*}
        {#\|(?:[^|]|\|(?!#))*(?:\|#)?}
        {"(?:[^"\\]|\\.)*"?}
        {#\\(?:x[0-9a-fA-F]+|[[:alpha:]]+|.)}
        {#;} {#\(} {[(\[]} {[)\]]} {,@} {[',`@]}
        {[^][\s(){}";'`,]+}
    } |]
    # delimitadores de um átomo
    variable delims "()\[\]\{\}\";'`, \t\n\r"

    # tclint-disable line-length
    variable indexer {// Gerado pelo tcode (qconsole): classes e fontes dos jars para o autocompletar.
import java.io.*;
import java.net.*;
import java.nio.file.*;
import java.util.*;
import java.util.regex.*;
import java.util.zip.*;

public class TcodeIndex {
    // acesso: null = não público/sintético; senão c, i (interface), e, a
    static String kindOf(InputStream ins) throws IOException {
        DataInputStream d = new DataInputStream(new BufferedInputStream(ins));
        if (d.readInt() != 0xCAFEBABE) return null;
        d.readUnsignedShort(); d.readUnsignedShort();
        int n = d.readUnsignedShort();
        for (int i = 1; i < n; i++) {
            int tag = d.readUnsignedByte();
            switch (tag) {
                case 1: d.skipBytes(d.readUnsignedShort()); break;
                case 5: case 6: d.skipBytes(8); i++; break;
                case 7: case 8: case 16: case 19: case 20: d.skipBytes(2); break;
                case 15: d.skipBytes(3); break;
                case 3: case 4: case 9: case 10: case 11: case 12: case 17: case 18:
                    d.skipBytes(4); break;
                default: return null;
            }
        }
        int acc = d.readUnsignedShort();
        if ((acc & 0x0001) == 0 || (acc & 0x9000) != 0) return null;
        return (acc & 0x2000) != 0 ? "a" : (acc & 0x4000) != 0 ? "e" : (acc & 0x0200) != 0 ? "i" : "c";
    }

    static boolean wanted(String name) {
        return name.endsWith(".class") && !name.contains("$") && !name.startsWith("META-INF/")
            && !name.endsWith("module-info.class") && !name.endsWith("package-info.class");
    }

    static void write(File out, String text) throws IOException {
        File tmp = new File(out.getPath() + ".tmp");
        Files.writeString(tmp.toPath(), text);
        Files.move(tmp.toPath(), out.toPath(), StandardCopyOption.REPLACE_EXISTING);
    }

    public static void main(String[] a) throws Exception {
        if (a.length >= 3 && a[0].equals("classes")) classes(a);
        else if (a.length >= 3 && a[0].equals("sources")) sources(a);
        else {
            System.err.println("uso: TcodeIndex classes SAÍDA CACHE-JDK JAR... | sources SAÍDA CACHE REPO... -- JAR...");
            System.exit(2);
        }
    }

    // classes SAÍDA CACHE-JDK JAR...: J jar, C fqn tipo índice-do-jar, K jar
    // da biblioteca do Java (gravado uma vez por versão em CACHE-JDK) e KS src.zip
    static void classes(String[] a) throws Exception {
        File out = new File(a[1]);
        File cache = new File(a[2]);
        Set<String> seen = new HashSet<>();
        StringBuilder sb = new StringBuilder();
        int j = 0;
        for (int k = 3; k < a.length; k++) {
            String path = a[k];
            File f = new File(path);
            if (!f.isFile() || !path.endsWith(".jar")) continue;
            sb.append("J\t").append(path).append('\n');
            try (ZipFile z = new ZipFile(f)) {
                for (Enumeration<? extends ZipEntry> en = z.entries(); en.hasMoreElements();) {
                    ZipEntry e = en.nextElement();
                    if (!wanted(e.getName())) continue;
                    String n = e.getName();
                    String fqn = n.substring(0, n.length() - 6).replace('/', '.');
                    if (!seen.add(fqn)) continue;
                    String kd = null;
                    try (InputStream in = z.getInputStream(e)) { kd = kindOf(in); } catch (Exception ex) {}
                    if (kd != null) sb.append("C\t").append(fqn).append('\t').append(kd).append('\t').append(j).append('\n');
                }
            } catch (Exception ex) {}
            j++;
        }
        StringBuilder head = new StringBuilder();
        try {
            FileSystem fs = FileSystems.getFileSystem(URI.create("jrt:/"));
            File jdkJar = new File(cache, "jdk-" + System.getProperty("java.version") + ".jar");
            File jdkTmp = new File(jdkJar.getPath() + ".tmp" + ProcessHandle.current().pid());
            cache.mkdirs();
            ZipOutputStream zout = jdkJar.isFile() ? null : new ZipOutputStream(new FileOutputStream(jdkTmp));
            try (DirectoryStream<Path> mods = Files.newDirectoryStream(fs.getPath("/modules"))) {
                for (Path mod : mods) {
                    if (!mod.getFileName().toString().startsWith("java.")) continue;
                    List<Path> all;
                    try (var w = Files.walk(mod)) { all = w.toList(); }
                    for (Path p : all) {
                        String rel = mod.relativize(p).toString();
                        if (!rel.endsWith(".class") || !rel.matches("(java|javax|org/w3c|org/xml)/.*")) continue;
                        if (zout != null) {
                            zout.putNextEntry(new ZipEntry(rel));
                            Files.copy(p, zout);
                            zout.closeEntry();
                        }
                        if (!wanted(rel)) continue;
                        String fqn = rel.substring(0, rel.length() - 6).replace('/', '.');
                        if (!seen.add(fqn)) continue;
                        String kd = null;
                        try (InputStream in = Files.newInputStream(p)) { kd = kindOf(in); } catch (Exception ex) {}
                        if (kd != null) sb.append("C\t").append(fqn).append('\t').append(kd).append("\t-1\n");
                    }
                }
            }
            if (zout != null) {
                zout.close();
                if (!jdkTmp.renameTo(jdkJar)) jdkTmp.delete();
            }
            File srcZip = new File(System.getProperty("java.home"), "lib/src.zip");
            if (srcZip.isFile()) head.append("KS\t").append(srcZip.getPath()).append('\n');
            if (jdkJar.isFile()) head.append("K\t").append(jdkJar.getPath()).append('\n');
        } catch (Exception ex) {}
        write(out, head.toString() + sb);
    }

    // sources SAÍDA CACHE REPO... -- JAR...: S jar fontes, para os jars de
    // um repositório Maven (~/.m2) ou do cache do Gradle; os -sources.jar que
    // faltam são baixados dos repositórios (e do Maven Central) para CACHE
    static final Pattern M2 = Pattern.compile("^(.*)/repository/(.+)/([^/]+)/([^/]+)/\\3-\\4\\.jar$");
    static final Pattern GR = Pattern.compile("^(.*/files-2\\.1)/([^/]+)/([^/]+)/([^/]+)/[^/]+/\\3-\\4\\.jar$");

    static void sources(String[] a) throws Exception {
        File out = new File(a[1]);
        File cache = new File(a[2]);
        List<String> repos = new ArrayList<>();
        int k = 3;
        for (; k < a.length && !a[k].equals("--"); k++) repos.add(a[k].replaceAll("/+$", ""));
        repos.add("https://repo.maven.apache.org/maven2");
        boolean offline = "yes".equals(System.getenv("KAWA_DEPS_OFFLINE"));
        StringBuilder sb = new StringBuilder();
        for (k++; k < a.length; k++) {
            String jar = a[k].replace('\\', '/');
            String src = null, gpath = null, art = null, ver = null;
            Matcher m = M2.matcher(jar);
            Matcher g = GR.matcher(jar);
            if (m.matches()) {
                gpath = m.group(2); art = m.group(3); ver = m.group(4);
                File s = new File(jar.substring(0, jar.length() - 4) + "-sources.jar");
                if (s.isFile()) src = s.getPath();
            } else if (g.matches()) {
                gpath = g.group(2).replace('.', '/'); art = g.group(3); ver = g.group(4);
                File[] hs = new File(g.group(1) + "/" + g.group(2) + "/" + art + "/" + ver).listFiles();
                if (hs != null) for (File h : hs) {
                    File s = new File(h, art + "-" + ver + "-sources.jar");
                    if (s.isFile()) { src = s.getPath(); break; }
                }
            } else continue;
            if (src == null) {
                File dest = new File(cache, gpath + "/" + art + "-" + ver + "-sources.jar");
                File none = new File(dest.getPath() + ".none");
                if (dest.isFile()) src = dest.getPath();
                else if (!none.isFile() && !offline) {
                    dest.getParentFile().mkdirs();
                    for (String r : repos) {
                        if (fetch(r + "/" + gpath + "/" + art + "/" + ver + "/" + art + "-" + ver + "-sources.jar", dest)) {
                            src = dest.getPath();
                            break;
                        }
                    }
                    if (src == null) none.createNewFile();
                }
            }
            if (src != null) sb.append("S\t").append(a[k]).append('\t').append(src).append('\n');
        }
        write(out, sb.toString());
    }

    static boolean fetch(String url, File dest) {
        try {
            HttpURLConnection c = (HttpURLConnection) URI.create(url).toURL().openConnection();
            c.setConnectTimeout(10000);
            c.setReadTimeout(60000);
            if (c.getResponseCode() != 200) return false;
            File tmp = new File(dest.getPath() + ".part");
            try (InputStream in = c.getInputStream()) {
                Files.copy(in, tmp.toPath(), StandardCopyOption.REPLACE_EXISTING);
            }
            Files.move(tmp.toPath(), dest.toPath(), StandardCopyOption.REPLACE_EXISTING);
            return true;
        } catch (Exception e) {
            return false;
        }
    }
}
}
    # tclint-enable line-length
}

# --- classpath ------------------------------------------------------------------

# Diretivas ";;> using ..." no começo do texto, lidas como no bin/kawa
# (depois de um "#!" e da linha de opções de um "#!... \"): dict deps
# repos cp (caminhos absolutos, relativos à pasta dir).
proc qc::kawa::directives {text dir} {
    set deps {}
    set repos {}
    set cp {}
    set first yes
    foreach line [split [string range $text 0 20000] \n] {
        set line [string trimright $line \r]
        if {$first ne "no"} {
            if {$first eq "yes" && [string match "#!*" $line]} {
                set first [expr {[string match {*\\} $line] ? "meta" : "no"}]
                continue
            }
            if {$first eq "meta"} {
                set first no
                continue
            }
            set first no
        }
        if {![string match ";;>*" $line]} {break}
        if {![string match ";;> using *" $line]} {continue}
        set words [regexp -all -inline {\S+} [string range $line 10 end]]
        set rest [lrange $words 1 end]
        switch -- [lindex $words 0] {
            dep - deps {lappend deps {*}$rest}
            repo - repos - repository {lappend repos {*}$rest}
            classpath - cp {
                foreach p $rest {lappend cp [file normalize [file join $dir $p]]}
            }
        }
    }
    return [dict create deps $deps repos $repos cp $cp]
}

# Jars de uma entrada de classpath (dir/* = os jars da pasta).
proc qc::kawa::cpJars {p} {
    if {[file tail $p] eq "*"} {
        return [lsort [glob -nocomplain -types f -directory [file dirname $p] *.jar *.JAR]]
    }
    if {[file isfile $p] && [string match -nocase *.jar $p]} {return [list $p]}
    return {}
}

# Instalação do Kawa (<pasta>/lib/kawa.jar), a partir do executável do
# runner; "" se não houver.
proc qc::kawa::kawaDir {} {
    set rn ""
    foreach r [::qc::lget runners scheme-kawa] {
        if {[dict get $r name] eq "kawa"} {set rn $r}
    }
    if {$rn eq ""} {return ""}
    set exe [lindex [::qc::findExe $rn scheme-kawa] 0]
    if {$exe eq "" || ![file exists $exe]} {return ""}
    for {set i 0} {$i < 10 && [file type $exe] eq "link"} {incr i} {
        set exe [file normalize [file join [file dirname $exe] [file readlink $exe]]]
    }
    set d [file dirname [file dirname [file normalize $exe]]]
    if {[file isfile [file join $d lib kawa.jar]]} {return $d}
    return ""
}

# Jars do Kawa: kawa.jar e os opcionais (kawa-swing.jar...), sem o
# kawart.jar (só o runtime, repetido) e o servidor de linguagem.
proc qc::kawa::kawaJars {kd} {
    if {$kd eq ""} {return {}}
    set out [list [file join $kd lib kawa.jar]]
    foreach j [lsort [glob -nocomplain -types f -directory [file join $kd lib] kawa-*.jar]] {
        if {![string match kawa-lsp* [file tail $j]]} {lappend out $j}
    }
    return $out
}

# Raiz do classpath do arquivo atual: a do projeto Gradle, ou
# "kawa:<id>" (diretivas, Kawa e CLASSPATH). Cache de 3 s por arquivo.
proc qc::kawa::currentRoot {} {
    variable K
    variable R
    set f $::qc::file
    set dir [expr {$f eq "" ? [::qc::envDir] : [file dirname [file normalize $f]]}]
    set head [$::qc::ed get 1.0 60.0]
    if {![regexp {(?n)^;;> using } $head]} {set head ""}
    set now [clock milliseconds]
    if {[info exists K($f)]} {
        lassign $K($f) t h root
        if {$now - $t < 3000 && $h eq $head} {return $root}
    }
    set root ""
    if {$f ne ""} {set root [::qc::gradle::root $dir]}
    if {$root eq ""} {
        set d [directives $head $dir]
        set kd [kawaDir]
        set jars [kawaJars $kd]
        foreach p [dict get $d cp] {lappend jars {*}[cpJars $p]}
        set ecp [::qc::withEnv $dir {
            expr {[info exists ::env(CLASSPATH)] ? $::env(CLASSPATH) : ""}
        }]
        set sep [expr {$::tcl_platform(platform) eq "windows" ? ";" : ":"}]
        foreach p [split $ecp $sep] {
            if {$p ne ""} {lappend jars {*}[cpJars [file normalize [file join $dir $p]]]}
        }
        set jars [lsort -unique $jars]
        set spec [dict create kawadir $kd jars $jars deps [dict get $d deps] \
            repos [dict get $d repos] dir $dir]
        # tclint-disable-next-line command-args
        set id [format %08x [zlib crc32 [encoding convertto utf-8 \
            [list $kd $jars [dict get $d deps] [dict get $d repos]]]]]
        set root kawa:$id
        set R($root) $spec
    }
    set K($f) [list $now $head $root]
    return $root
}

proc qc::kawa::cacheDir {root} {
    set d [file join [::qc::gradle::cacheBase] kawa [string range $root 5 end]]
    file mkdir $d
    return $d
}

# Arquivo com o classpath das dependências, no cache do bin/kawa (mesma
# chave: cksum de "repos -- deps", uma por linha).
proc qc::kawa::depsFile {deps repos} {
    if {[info exists ::env(XDG_CACHE_HOME)] && $::env(XDG_CACHE_HOME) ne ""} {
        set base $::env(XDG_CACHE_HOME)
    } else {
        set base [file join [::qc::homeDir] .cache]
    }
    set s [join [list {*}$repos -- {*}$deps] \n]\n
    if {[catch {exec cksum << $s} r]} {return ""}
    return [file join $base kawa deps [lindex $r 0].cp]
}

# Jars das dependências já resolvidas (ou "-" se ainda não foram).
proc qc::kawa::depJars {spec} {
    set deps [dict get $spec deps]
    if {![llength $deps]} {return {}}
    set f [depsFile $deps [dict get $spec repos]]
    if {$f eq "" || ![file isfile $f] || [catch {::qc::readFile $f} data]} {return -}
    set sep [expr {$::tcl_platform(platform) eq "windows" ? ";" : ":"}]
    set out {}
    foreach p [split [string trim [lindex [split $data \n] 0]] $sep] {
        if {$p eq ""} {continue}
        if {![file exists $p]} {return -}
        lappend out $p
    }
    return $out
}

# O que, se mudar, pede um novo índice.
proc qc::kawa::stamp {root} {
    variable R
    variable format
    set spec $R($root)
    set out [list format $format deps [dict get $spec deps] repos [dict get $spec repos]]
    foreach j [dict get $spec jars] {
        if {[catch {file mtime $j} mt]} {set mt 0}
        lappend out $j $mt
    }
    return $out
}

# java do JAVA_HOME (como o bin/kawa), senão do PATH.
proc qc::kawa::javaExe {dir} {
    return [::qc::withEnv $dir {
        set j ""
        if {[info exists ::env(JAVA_HOME)] && $::env(JAVA_HOME) ne ""} {
            foreach n {java java.exe} {
                set p [file join $::env(JAVA_HOME) bin $n]
                if {[file isfile $p]} {
                    set j $p
                    break
                }
            }
        }
        if {$j eq ""} {set j [lindex [auto_execok java] 0]}
        set j
    }]
}

proc qc::kawa::indexerFile {} {
    variable indexer
    set d [file join [::qc::gradle::cacheBase] kawa]
    file mkdir $d
    set f [file join $d TcodeIndex.java]
    if {![file isfile $f] || [catch {::qc::readFile $f} old] || $old ne $indexer} {
        ::qc::writeFile $f $indexer
    }
    return $f
}

# Prepara o índice de root (Gradle: o do lang/groovy-gradle.tcl).
proc qc::kawa::ensure {root} {
    variable R
    upvar #0 ::qc::gradle::G G
    if {![string match kawa:* $root]} {
        ::qc::gradle::ensure $root
        return
    }
    if {![info exists G($root,state)]} {
        array set G [list $root,state idle $root,stamp "" $root,failed "" \
            $root,cls [dict create] $root,where [dict create] $root,jars {} \
            $root,jdk "" $root,ext {} $root,jdksrc "" $root,srcjar [dict create] \
            $root,sstamp "" $root,sfailed ""]
        set dir [cacheDir $root]
        ::qc::gradle::loadCache $root $dir
        ::qc::gradle::loadSources $root $dir
        kawaSources $root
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

proc qc::kawa::fail {root st msg} {
    upvar #0 ::qc::gradle::G G
    set G($root,state) idle
    set G($root,failed) $st
    set ::qc::status $msg
}

# Primeiro as dependências (se faltar resolver), depois as classes.
proc qc::kawa::refresh {root st} {
    variable R
    upvar #0 ::qc::gradle::G G
    set spec $R($root)
    set dir [dict get $spec dir]
    set java [javaExe $dir]
    if {$java eq ""} {
        fail $root $st "Kawa: java não encontrado (nem no JAVA_HOME, nem no PATH) para ler o classpath"
        return
    }
    set dj [depJars $spec]
    if {$dj eq "-"} {
        set kd [dict get $spec kawadir]
        if {$kd eq "" || ![file isfile [file join $kd lib deps kawa-deps.jar]]} {
            fail $root $st "Kawa: as diretivas \"using dep\" pedem o lib/deps/kawa-deps.jar do Kawa"
            return
        }
        set cmd [list $java -cp [file join $kd lib deps *] gnu.kawa.deps.Resolve]
        foreach r [dict get $spec repos] {lappend cmd -r $r}
        if {[info exists ::env(KAWA_DEPS_OFFLINE)] && $::env(KAWA_DEPS_OFFLINE) eq "yes"} {
            lappend cmd --offline
        }
        lappend cmd {*}[dict get $spec deps]
        set G($root,state) running
        set ::qc::status "Kawa: resolvendo as dependências das diretivas (em segundo plano)…"
        ::qc::toolExec $cmd $dir [list qc::kawa::depsDone $root $st]
        return
    }
    runIndex $root $st [concat [dict get $spec jars] $dj]
}

proc qc::kawa::depsDone {root st code out err} {
    variable R
    set spec $R($root)
    set cp [string trim [lindex [split [string trim $out] \n] end]]
    if {$code ne "0" || $cp eq ""} {
        set msg [string trim [lindex [split [string trim $err] \n] end]]
        fail $root $st "Kawa: não foi possível resolver as dependências: $msg"
        return
    }
    set f [depsFile [dict get $spec deps] [dict get $spec repos]]
    if {$f ne ""} {
        catch {
            file mkdir [file dirname $f]
            ::qc::writeFile $f.[pid] $cp\n
            file rename -force $f.[pid] $f
        }
    }
    set sep [expr {$::tcl_platform(platform) eq "windows" ? ";" : ":"}]
    runIndex $root $st [concat [dict get $spec jars] [split $cp $sep]]
}

proc qc::kawa::runIndex {root st jars} {
    variable R
    upvar #0 ::qc::gradle::G G
    set dir [cacheDir $root]
    set wd [dict get $R($root) dir]
    set G($root,state) running
    set ::qc::status "Kawa: lendo as classes do classpath (em segundo plano)…"
    set cmd [list [javaExe $wd] [indexerFile] classes [file join $dir run-classes.txt] \
        [file join [::qc::gradle::cacheBase] gradle] {*}$jars]
    ::qc::toolExec $cmd $dir [list qc::kawa::indexDone $root $st]
}

proc qc::kawa::indexDone {root st code out err} {
    upvar #0 ::qc::gradle::G G
    set dir [cacheDir $root]
    set idx [file join $dir run-classes.txt]
    set log [file join $dir index.log]
    catch {::qc::writeFile $log "$out\n$err"}
    if {$code ne "0" || ![file isfile $idx]} {
        set msg [string trim [lindex [split [string trim $err] \n] 0]]
        fail $root $st "Kawa: falha ao ler o classpath: $msg (detalhes: $log)"
        return
    }
    set G($root,state) idle
    file rename -force $idx [file join $dir classes.txt]
    ::qc::writeFile [file join $dir stamp] $st
    ::qc::gradle::loadCache $root $dir
    kawaSources $root
    set ::qc::status "Kawa: [dict size $G($root,cls)] nomes de classes de\
        [llength $G($root,jars)] jars e do Java indexados"
    unset -nocomplain G($root,checked)
    # tclint-disable-next-line command-args
    after 100 [list qc::kawa::ensure $root]
}

# Segunda etapa: os -sources.jar das dependências (pode baixar).
proc qc::kawa::refreshSources {root st} {
    variable R
    upvar #0 ::qc::gradle::G G
    set jars [lmap j $G($root,jars) {
        if {![regexp {/repository/|/files-2\.1/} [string map {\\ /} $j]]} {continue}
        set j
    }]
    if {![llength $jars]} {
        set G($root,sstamp) $st
        return
    }
    set dir [cacheDir $root]
    set wd [dict get $R($root) dir]
    set G($root,state) running
    set ::qc::status "Kawa: procurando os fontes das dependências (em segundo plano)…"
    set cmd [list [javaExe $wd] [indexerFile] sources [file join $dir run-sources.txt] \
        [file join [::qc::gradle::cacheBase] kawa sources] {*}[dict get $R($root) repos] -- {*}$jars]
    ::qc::toolExec $cmd $dir [list qc::kawa::sourcesDone $root $st]
}

proc qc::kawa::sourcesDone {root st code out err} {
    upvar #0 ::qc::gradle::G G
    set G($root,state) idle
    set dir [cacheDir $root]
    set f [file join $dir run-sources.txt]
    catch {::qc::writeFile [file join $dir sources.log] "$out\n$err"}
    if {$code ne "0" || ![file isfile $f]} {
        set G($root,sfailed) $st
        return
    }
    file rename -force $f [file join $dir sources.txt]
    ::qc::writeFile [file join $dir sstamp] $st
    ::qc::gradle::loadSources $root $dir
    kawaSources $root
    set ::qc::status "Kawa: fontes de [dict size $G($root,srcjar)] jars prontos"
}

# Kawa compilado do próprio repositório (<repo>/build/install/kawa): os
# fontes Java ficam na árvore do repositório.
proc qc::kawa::kawaSources {root} {
    variable R
    upvar #0 ::qc::gradle::G G
    if {![info exists R($root)]} {return}
    set kd [dict get $R($root) kawadir]
    if {$kd eq ""} {return}
    set repo [file dirname [file dirname [file dirname $kd]]]
    if {![file isdirectory [file join $repo gnu kawa]]} {return}
    set lib [file join $kd lib]
    foreach j $G($root,jars) {
        if {[file dirname $j] eq $lib} {dict set G($root,srcjar) $j $repo}
    }
}

# Linguagem > Recarregar classpath.
proc qc::kawa::reloadCurrent {} {
    variable K
    upvar #0 ::qc::gradle::G G
    array unset K
    set root [currentRoot]
    if {![string match kawa:* $root]} {
        ::qc::gradle::reloadCurrent
        return
    }
    ensure $root
    if {$G($root,state) eq "running"} {
        set ::qc::status "O classpath do Kawa já está sendo lido"
        return
    }
    set G($root,sstamp) ""
    set G($root,sfailed) ""
    refresh $root [stamp $root]
}

# --- análise do código --------------------------------------------------------------

# Itens do texto (deslocamentos absolutos): {s átomo início fim},
# {t "" início fim} string, {l filhos início fim} lista ("(", "[" ou "#(";
# sem fechar, fim = último caractere), {q citação início fim}.
proc qc::kawa::parse {text {from 0} {to end}} {
    variable tokRe
    set s [string range $text $from $to]
    set stack {}
    set cur {}
    foreach m [regexp -all -inline -indices -- $tokRe $s] {
        lassign $m a z
        set c [string index $s $a]
        switch -- $c {
            ";" {continue}
            "(" - "\[" {
                lappend stack [list $cur [expr {$a + $from}]]
                set cur {}
            }
            ")" - "\]" {
                if {![llength $stack]} {continue}
                lassign [lindex $stack end] up o
                set stack [lrange $stack 0 end-1]
                lappend up [list l $cur $o [expr {$z + $from}]]
                set cur $up
                unset up
            }
            "\"" {lappend cur [list t "" [expr {$a + $from}] [expr {$z + $from}]]}
            "'" - "`" - "," - "@" {
                lappend cur [list q [string range $s $a $z] [expr {$a + $from}] [expr {$z + $from}]]
            }
            "#" {
                set d [string index $s $a+1]
                if {$d in {| ;}} {continue}
                if {$d eq "("} {
                    lappend stack [list $cur [expr {$a + $from}]]
                    set cur {}
                    continue
                }
                lappend cur [list s [string range $s $a $z] [expr {$a + $from}] [expr {$z + $from}]]
            }
            default {
                lappend cur [list s [string range $s $a $z] [expr {$a + $from}] [expr {$z + $from}]]
            }
        }
    }
    set end [expr {$from + [string length $s] - 1}]
    while {[llength $stack]} {
        lassign [lindex $stack end] up o
        set stack [lrange $stack 0 end-1]
        lappend up [list l $cur $o $end]
        set cur $up
        unset up
    }
    return $cur
}

# Forma que começa em off: até a próxima linha com "(" na coluna 0.
proc qc::kawa::parseAt {text off} {
    set z end
    if {[regexp -start [expr {$off + 1}] -indices {\n\(} $text m]} {set z [lindex $m 0]}
    return [lindex [parse $text $off $z] 0]
}

# Contexto para avaliar tipos no texto: aliases e classes importadas
# (imp: nome -> tipo como no código), classes do arquivo (cls: nome ->
# {supertipos}), a forma de nível superior em volta de off (cur).
proc qc::kawa::context {root text off} {
    variable classForms
    set imp [dict create]
    set al [dict create]
    set cls [dict create]
    set re {\((?:import|define-alias|define-private-alias|define-simple-class|define-class)(?=[\s)])}
    foreach m [regexp -all -inline -indices -- $re $text] {
        set a [lindex $m 0]
        # fora de comentários: nada de ";" antes, na mesma linha
        set ls [string last \n $text $a]
        if {[string first ";" [string range $text $ls+1 $a]] >= 0} {continue}
        set it [parseAt $text $a]
        set kids [lindex $it 1]
        set head [lindex $kids 0 1]
        switch -- $head {
            import {
                foreach sp [lrange $kids 1 end] {
                    if {[lindex $sp 0] ne "l" || [lindex $sp 1 0 1] ne "class"} {continue}
                    set pkg [lindex $sp 1 1 1]
                    foreach x [lrange [lindex $sp 1] 2 end] {
                        if {[lindex $x 0] eq "s"} {
                            dict set imp [lindex $x 1] $pkg.[lindex $x 1]
                        } elseif {[lindex $x 0] eq "l" && [llength [lindex $x 1]] == 2} {
                            dict set imp [lindex $x 1 1 1] $pkg.[lindex $x 1 0 1]
                        }
                    }
                }
            }
            define-alias - define-private-alias {
                if {[lindex $kids 1 0] eq "s" && [lindex $kids 2 0] eq "s"} {
                    dict set imp [lindex $kids 1 1] [lindex $kids 2 1]
                    dict set al [lindex $kids 1 1] 1
                }
            }
            default {
                if {[lindex $kids 1 0] ne "s"} {continue}
                set sup {}
                if {[lindex $kids 2 0] eq "l"} {
                    foreach x [lindex $kids 2 1] {
                        if {[lindex $x 0] eq "s"} {lappend sup [lindex $x 1]}
                    }
                }
                dict set cls [lindex $kids 1 1] $sup
            }
        }
    }
    # forma de nível superior em volta de off
    set a [string last "\n(" $text [expr {$off - 1}]]
    set a [expr {$a < 0 ? 0 : $a + 1}]
    set z end
    if {[regexp -start $off -indices {\n\(} $text m]} {set z [lindex $m 0]}
    return [dict create root $root text $text imp $imp al $al cls $cls \
        cur [parse $text $a $z] depth 0]
}

# Tipo escrito a partir de off ("int", "java.util.List[String]", "int[]",
# "<java.lang.String>").
proc qc::kawa::typeAt {text off} {
    if {[regexp -start $off {\A<?[^][\s(){}";'`,]+>?(?:\[[^][]*\])*} $text m]} {
        return $m
    }
    return ""
}

# Declaração em items[i] ("x", "x ::T", "x :: T", "x::T"): {nome tipo
# índice-do-próximo-item}; "" se items[i] não é um nome.
proc qc::kawa::declAt {text items i} {
    set it [lindex $items $i]
    if {[lindex $it 0] ne "s"} {return ""}
    lassign $it - sym a z
    set j [expr {$i + 1}]
    if {[regexp -indices {^[^:]+(::)} $sym -> cc]} {
        set nm [string range $sym 0 [lindex $cc 0]-1]
        set ty [typeAt $text [expr {$a + [lindex $cc 1] + 1}]]
        set last $z
    } else {
        set nm $sym
        set ty ""
        set nx [lindex $items $j]
        if {[lindex $nx 0] ne "s"} {return [list $nm "" $j]}
        set ns [lindex $nx 1]
        if {$ns eq "::"} {
            set tt [lindex $items $j+1]
            if {[lindex $tt 0] ne "s"} {return [list $nm "" [expr {$j + 1}]]}
            set ty [typeAt $text [lindex $tt 2]]
            set last [lindex $tt 3]
            incr j 2
        } elseif {[string match ::* $ns]} {
            set ty [typeAt $text [expr {[lindex $nx 2] + 2}]]
            set last [lindex $nx 3]
            incr j
        } else {
            return [list $nm "" $j]
        }
    }
    # "[...]" colados ao tipo (int[], List[String]) fazem parte dele
    while {
        [lindex $items $j 0] eq "l" && [lindex $items $j 2] == $last + 1
        && [string index $text $last+1] eq "\["
    } {
        set last [lindex $items $j 3]
        incr j
    }
    return [list $nm $ty $j]
}

# Parâmetros (lista de itens: x, x ::T, (x ::T valor), #!optional...):
# dict nome -> {tipo item-inicial}.
proc qc::kawa::formals {text items} {
    set out [dict create]
    set i 0
    while {$i < [llength $items]} {
        set it [lindex $items $i]
        if {[lindex $it 0] eq "l"} {
            set d [declAt $text [lindex $it 1] 0]
            if {$d ne ""} {dict set out [lindex $d 0] [list [lindex $d 1] ""]}
            incr i
            continue
        }
        if {[lindex $it 0] ne "s" || [string match #!* [lindex $it 1]]} {
            incr i
            continue
        }
        set d [declAt $text $items $i]
        dict set out [lindex $d 0] [list [lindex $d 1] ""]
        set i [lindex $d 2]
    }
    return $out
}

# (define nome ::T valor) e afins: {nome tipo item-inicial} ou "".
proc qc::kawa::defineOf {text kids} {
    variable defForms
    if {[lindex $kids 0 1] ni $defForms} {return ""}
    set d [declAt $text $kids 1]
    if {$d eq ""} {return ""}
    lassign $d nm ty j
    return [list $nm $ty [lindex $kids $j]]
}

# Campo de define-simple-class: (nome ::T init: valor ...).
proc qc::kawa::fieldOf {text kids} {
    set d [declAt $text $kids 0]
    if {$d eq ""} {return ""}
    lassign $d nm ty j
    set init ""
    for {set k $j} {$k < [llength $kids]} {incr k} {
        if {[lindex $kids $k 1] in {init: init-form: init-value:}} {
            set init [lindex $kids $k+1]
            break
        }
    }
    return [list $nm $ty $init]
}

# Listas que contêm pos, de fora para dentro.
proc qc::kawa::pathTo {items pos} {
    set path {}
    while 1 {
        set hit ""
        foreach it $items {
            if {[lindex $it 0] eq "l" && [lindex $it 2] < $pos && $pos <= [lindex $it 3]} {
                set hit $it
                break
            }
        }
        if {$hit eq ""} {break}
        lappend path $hit
        set items [lindex $hit 1]
    }
    return $path
}

# Declaração de name visível em pos: {tipo item-inicial} ou "" (não achada).
proc qc::kawa::binding {ctx name pos} {
    variable letForms
    variable classForms
    variable defForms
    set text [dict get $ctx text]
    set path [pathTo [dict get $ctx cur] $pos]
    for {set k [expr {[llength $path] - 1}]} {$k >= 0} {incr k -1} {
        set kids [lindex $path $k 1]
        set head [lindex $kids 0]
        set h [expr {[lindex $head 0] eq "s" ? [lindex $head 1] : ""}]
        # defines internos antes de pos (o mais próximo primeiro)
        for {set i [expr {[llength $kids] - 1}]} {$i >= 1} {incr i -1} {
            set c [lindex $kids $i]
            if {[lindex $c 3] >= $pos || [lindex $c 0] ne "l"} {continue}
            set d [defineOf $text [lindex $c 1]]
            if {$d ne "" && [lindex $d 0] eq $name} {return [lrange $d 1 2]}
        }
        if {$h in $letForms || $h eq "do"} {
            set bi 1
            if {$h ne "do" && [lindex $kids 1 0] eq "s"} {set bi 2} ;# let nomeado
            set B [lindex $kids $bi]
            if {[lindex $B 0] ne "l" || [lindex $B 2] >= $pos} {continue}
            set bs [lindex $B 1]
            for {set i [expr {[llength $bs] - 1}]} {$i >= 0} {incr i -1} {
                set b [lindex $bs $i]
                if {[lindex $b 0] ne "l"} {continue}
                # dentro das ligações: só as anteriores (let*)
                if {$pos <= [lindex $B 3] && [lindex $b 3] >= $pos} {continue}
                set d [declAt $text [lindex $b 1] 0]
                if {$d ne "" && [lindex $d 0] eq $name} {
                    return [list [lindex $d 1] [lindex $b 1 [lindex $d 2]]]
                }
            }
        } elseif {$h in {lambda named-lambda}} {
            set F [lindex $kids [expr {$h eq "lambda" ? 1 : 2}]]
            if {[lindex $F 0] eq "l" && [lindex $F 3] < $pos} {
                set fs [formals $text [lindex $F 1]]
                if {[dict exists $fs $name]} {return [dict get $fs $name]}
            }
        } elseif {$h in $defForms && [lindex $kids 1 0] eq "l"} {
            set F [lindex $kids 1]
            if {[lindex $F 3] < $pos} {
                set fs [formals $text [lrange [lindex $F 1] 1 end]]
                if {[dict exists $fs $name]} {return [dict get $fs $name]}
            }
        } elseif {[lindex $head 0] eq "l" && [lindex $head 3] < $pos} {
            # método de define-simple-class: ((nome parâmetros...) ::R corpo)
            set fs [formals $text [lrange [lindex $head 1] 1 end]]
            if {[dict exists $fs $name]} {return [dict get $fs $name]}
        } elseif {$h in $classForms || $h eq "object"} {
            foreach c [lrange $kids [expr {$h eq "object" ? 2 : 3}] end] {
                if {[lindex $c 0] ne "l" || [lindex $c 1 0 0] ne "s"} {continue}
                set d [fieldOf $text [lindex $c 1]]
                if {$d ne "" && [lindex $d 0] eq $name} {return [lrange $d 1 2]}
            }
        }
    }
    # nível superior (em qualquer ponto do arquivo)
    set N [::qc::reQuote $name]
    set re "(?n)^\\((?:[join [lmap x $defForms {::qc::reQuote $x}] |])\\s+${N}(?=\[\\s)\]|::)"
    if {[regexp -indices -- $re $text m]} {
        set it [parseAt $text [lindex $m 0]]
        set d [defineOf $text [lindex $it 1]]
        if {$d ne ""} {return [lrange $d 1 2]}
    }
    return ""
}

# Tipo escrito no código -> tipo ({C fqn args}, {A elem}, {P nome}) ou {}.
proc qc::kawa::resolveType {ctx s {depth 0}} {
    variable prims
    variable types
    set root [dict get $ctx root]
    set s [string trim $s]
    if {$s eq "" || $depth > 6} {return {}}
    set dims 0
    while {[regexp {^(.*)\[\]$} $s -> s]} {incr dims}
    set args {}
    if {[regexp {^([^\[]+)\[(.*)\]$} $s -> s a]} {
        set args [lmap x [regexp -all -inline {[^\s]+} $a] {
            set t [resolveType $ctx $x [expr {$depth + 1}]]
            if {$t eq ""} {set t {C java.lang.Object {}}}
            set t
        }]
    }
    regexp {^<(.+)>$} $s -> s
    set t {}
    if {$s in $prims} {
        set t [list P $s]
    } elseif {[dict exists [dict get $ctx imp] $s]} {
        set t [resolveType $ctx [dict get $ctx imp $s] [expr {$depth + 1}]]
    } elseif {[dict exists $types $s]} {
        set t [list C [dict get $types $s] {}]
    } elseif {[dict exists [dict get $ctx cls] $s]} {
        # classe do arquivo: pelos supertipos
        foreach x [dict get $ctx cls $s] {
            set t [resolveType $ctx $x [expr {$depth + 1}]]
            if {[lindex $t 0] eq "C"} {break}
        }
        if {[lindex $t 0] ne "C"} {set t {C java.lang.Object {}}}
    } elseif {[string first \$ $s] >= 0} {
        if {[::qc::jvm::classInfo $root $s] ne ""} {set t [list C $s {}]}
    } elseif {[string first . $s] >= 0} {
        set f [::qc::jvm::resolveName $root [list "" {} {}] $s]
        if {$f ne ""} {set t [list C $f {}]}
    }
    if {$t eq ""} {return {}}
    if {[llength $args] && [lindex $t 0] eq "C"} {set t [list C [lindex $t 1] $args]}
    for {set k 0} {$k < $dims} {incr k} {set t [list A $t]}
    return $t
}

# Classe do define-simple-class em volta de pos (para "this").
proc qc::kawa::thisType {ctx pos} {
    variable classForms
    foreach L [lreverse [pathTo [dict get $ctx cur] $pos]] {
        set kids [lindex $L 1]
        if {[lindex $kids 0 1] in $classForms && [lindex $kids 1 0] eq "s"} {
            return [resolveType $ctx [lindex $kids 1 1]]
        }
    }
    return {}
}

# Tipo de um átomo na posição pos: número, literal, "dono:parte", classe
# (estáticos: {S fqn}) ou variável.
proc qc::kawa::symType {ctx sym pos} {
    set root [dict get $ctx root]
    if {[dict get [dict incr ctx depth] depth] > 12} {return {}}
    if {[regexp {^[-+]?[0-9]+$} $sym]} {return {C gnu.math.IntNum {}}}
    if {[regexp {^[-+]?(?:[0-9]+\.[0-9]*|\.[0-9]+)(?:[eE][-+]?[0-9]+)?$} $sym]} {
        return {C gnu.math.DFloNum {}}
    }
    if {$sym in {#t #f #true #false}} {return {P boolean}}
    if {$sym eq "this"} {return [thisType $ctx $pos]}
    if {[regexp {^(.*[^:]):([^:]+)$} $sym -> owner part]} {
        set ot [symType $ctx $owner $pos]
        if {$ot eq ""} {return {}}
        if {[lindex $ot 0] eq "S" && $part eq "class"} {return {C java.lang.Class {}}}
        return [::qc::jvm::memberType $root $ot $part 0]
    }
    set b [binding $ctx $sym $pos]
    if {$b ne ""} {
        lassign $b ty init
        if {$ty ne ""} {return [::qc::jvm::concrete [resolveType $ctx $ty]]}
        if {$init ne ""} {return [exprType $ctx $init]}
        return {}
    }
    set t [resolveType $ctx $sym]
    if {[lindex $t 0] eq "C"} {return [list S [lindex $t 1]]}
    return {}
}

# Tipo do retorno de uma função do arquivo: (define (f ...) ::T ...).
proc qc::kawa::procType {ctx name} {
    variable defForms
    set text [dict get $ctx text]
    set N [::qc::reQuote $name]
    set re "(?n)^\\s*\\((?:[join [lmap x $defForms {::qc::reQuote $x}] |])\\s+\\(${N}\[\\s)\]"
    if {![regexp -indices -- $re $text m]} {return {}}
    set a [string first ( $text [lindex $m 0]]
    set kids [lindex [parseAt $text $a] 1]
    set nx [lindex $kids 2]
    if {[lindex $nx 0] ne "s"} {return {}}
    if {[lindex $nx 1] eq "::"} {
        set ty [typeAt $text [lindex $kids 3 2]]
    } elseif {[string match ::?* [lindex $nx 1]]} {
        set ty [typeAt $text [expr {[lindex $nx 2] + 2}]]
    } else {
        return {}
    }
    return [::qc::jvm::concrete [resolveType $ctx $ty]]
}

# Tipo de retorno do método name chamado com n argumentos.
proc qc::kawa::callRet {root t name n} {
    set best {}
    foreach m [::qc::jvm::members $root $t] {
        lassign $m mn kind st ps ret decl dep gdkf
        if {$mn ne $name || $kind ne "method" || $gdkf} {continue}
        if {[llength $ps] == $n} {return [::qc::jvm::concrete $ret]}
        if {$best eq ""} {set best [::qc::jvm::concrete $ret]}
    }
    return $best
}

# Tipo de um item (átomo, string ou lista).
proc qc::kawa::exprType {ctx it} {
    variable letForms
    set root [dict get $ctx root]
    if {[dict get [dict incr ctx depth] depth] > 12} {return {}}
    switch -- [lindex $it 0] {
        t {
            if {[::qc::jvm::classInfo $root gnu.lists.IString] ne ""} {return {C gnu.lists.IString {}}}
            return {C java.lang.String {}}
        }
        s {return [symType $ctx [lindex $it 1] [lindex $it 2]]}
        l {}
        default {return {}}
    }
    set kids [lindex $it 1]
    set head [lindex $kids 0]
    set n [expr {[llength $kids] - 1}]
    # ((expr):método ...)
    if {
        [lindex $head 0] eq "l" && [lindex $kids 1 0] eq "s"
        && [string match :?* [lindex $kids 1 1]] && [lindex $kids 1 2] == [lindex $head 3] + 1
    } {
        set ot [exprType $ctx $head]
        if {$ot eq ""} {return {}}
        return [callRet $root $ot [string range [lindex $kids 1 1] 1 end] [expr {$n - 1}]]
    }
    if {[lindex $head 0] ne "s"} {return {}}
    set h [lindex $head 1]
    if {[regexp {^(.*[^:]):([^:]+)$} $h -> owner m]} {
        if {$owner eq "*"} {
            set ot [exprType $ctx [lindex $kids 1]]
            if {$ot eq ""} {return {}}
            return [callRet $root $ot $m [expr {$n - 1}]]
        }
        set ot [symType $ctx $owner [lindex $head 2]]
        if {$ot eq ""} {return {}}
        if {[lindex $ot 0] eq "S"} {
            if {$m eq "new"} {return [list C [lindex $ot 1] {}]}
            set r [callRet $root $ot $m $n]
            if {$r eq ""} {set r [callRet $root [list C [lindex $ot 1] {}] $m [expr {$n - 1}]]}
            return $r
        }
        return [callRet $root $ot $m $n]
    }
    switch -- $h {
        make - as {
            if {[lindex $kids 1 0] ne "s"} {return {}}
            return [::qc::jvm::concrete [resolveType $ctx [lindex $kids 1 1]]]
        }
        invoke - invoke-static - field - static-field - slot-ref {
            set mi [lsearch -index 0 -start 2 $kids s]
            if {$mi < 0} {return {}}
            set m [lindex $kids $mi 1]
            set ot [exprType $ctx [lindex $kids 1]]
            if {$ot eq ""} {return {}}
            if {$h in {invoke-static static-field}} {set ot [list S [lindex $ot 1]]}
            if {$h in {field static-field slot-ref}} {return [::qc::jvm::memberType $root $ot $m 0]}
            return [callRet $root $ot $m [expr {$n - $mi}]]
        }
        this {return [thisType $ctx [lindex $head 2]]}
        cons {return {C gnu.lists.Pair {}}}
        begin {return [exprType $ctx [lindex $kids end]]}
        if {return [exprType $ctx [lindex $kids 2]]}
    }
    if {$h in $letForms} {return [exprType $ctx [lindex $kids end]]}
    # variável com um procedimento: não é construtor
    if {[binding $ctx $h [lindex $head 2]] ne ""} {return {}}
    set t [resolveType $ctx $h]
    if {[lindex $t 0] in {C A}} {return $t}
    return [procType $ctx $h]
}

# Dono de "dono:" (o ":" em off-1): {tipo chamada?}; chamada = o dono é o
# primeiro item de uma lista.
proc qc::kawa::ownerType {ctx off} {
    variable delims
    set text [dict get $ctx text]
    set a [expr {$off - 1}]
    set s $a
    while {$s > 0 && [string first [string index $text $s-1] $delims] < 0} {incr s -1}
    set owner [string range $text $s $a-1]
    if {$owner eq ""} {
        # (expr):, [vetor]: ou "texto":
        if {[string index $text $a-1] ni {) ] \"}} {return {}}
        set it [lastEnding [dict get $ctx cur] [expr {$a - 1}]]
        if {$it eq ""} {return {}}
        set t [exprType $ctx $it]
        set s [lindex $it 2]
    } else {
        set t [symType $ctx $owner $s]
    }
    if {$t eq ""} {return {}}
    return [list $t [expr {[string index $text $s-1] eq "("}]]
}

# Lista ou string que termina em z.
proc qc::kawa::lastEnding {items z} {
    foreach it $items {
        if {[lindex $it 0] ni {l t}} {continue}
        if {[lindex $it 3] == $z} {return $it}
        if {[lindex $it 0] ne "l"} {continue}
        if {[lindex $it 2] < $z && $z < [lindex $it 3]} {return [lastEnding [lindex $it 1] $z]}
    }
    return ""
}

# --- autocompletar --------------------------------------------------------------

# Itens {rótulo palavra ""} dos membros do tipo t; call=1: só métodos (e,
# para uma classe, "new"); senão campos, propriedades e métodos (e "class").
proc qc::kawa::items {root t call} {
    set out {}
    if {[lindex $t 0] eq "S"} {
        set short [::qc::jvm::tdisp $t]
        if {$call} {
            lappend out [list "new  (construtor de $short)" new ""]
        } else {
            lappend out [list "class  Class<$short>" class ""]
        }
    }
    # numa instância, os estáticos (permitidos em obj:nome) vão para o fim
    set ms [::qc::jvm::members $root $t]
    if {[lindex $t 0] ne "S"} {set ms [lsort -integer -index 2 $ms]}
    foreach m $ms {
        lassign $m n kind st ps ret decl dep gdkf
        if {$gdkf || ($call && $kind ne "method")} {continue}
        if {$kind eq "method"} {
            set pd [join [lmap p $ps {string trim "[::qc::jvm::tdisp [lindex $p 0]] [lindex $p 1]"}] ", "]
            set lbl "$n\($pd)  [::qc::jvm::tdisp $ret]"
        } else {
            set lbl "$n  [::qc::jvm::tdisp $ret]"
        }
        if {$dep} {append lbl "  (obsoleto)"}
        lappend out [list $lbl $n ""]
    }
    return $out
}

# 1 = o nome curto de fqn já se refere a ele (importado, alias ou tipo do
# Kawa); -1 = o nome já é de outra classe; 0 = precisa de import.
proc qc::kawa::visible {ctx fqn} {
    variable types
    set short [regsub {^.*\.} $fqn {}]
    if {[dict exists [dict get $ctx imp] $short]} {
        set t [resolveType $ctx $short]
        return [expr {[lindex $t 1] eq $fqn ? 1 : -1}]
    }
    if {[dict exists $types $short]} {
        return [expr {[dict get $types $short] eq $fqn ? 1 : -1}]
    }
    if {[dict exists [dict get $ctx cls] $short]} {return -1}
    return 0
}

proc qc::kawa::globQuote {s} {
    return [string map {\\ \\\\ * \\* ? \\? [ \\[ ] \\]} $s]
}

# Classes cujo nome começa por prefix (maiúscula): as visíveis como estão,
# as outras com o pacote no rótulo e o import ao aceitar.
proc qc::kawa::classItems {root ctx prefix} {
    set out {}
    foreach {short items} [::qc::gradle::candidates $root [globQuote $prefix]*] {
        foreach it $items {
            set fqn [lindex $it 0]
            switch -- [visible $ctx $fqn] {
                1 {lappend out [list $short $short ""]}
                0 {
                    set pkg [regsub {\.[^.]*$} $fqn {}]
                    lappend out [list "$short  ($pkg)" $short [list ::qc::kawa::addImport $fqn]]
                }
            }
        }
    }
    return $out
}

# Nomes qualificados: "java.util.Arr" -> java.util.ArrayList...,
# "java.ut" -> o pacote java.util.
proc qc::kawa::fqnItems {root prefix} {
    upvar #0 ::qc::gradle::G G
    set lt ""
    if {[string index $prefix 0] eq "<"} {
        set lt <
        set prefix [string range $prefix 1 end]
    }
    set base [string range $prefix 0 [string last . $prefix]]
    set seen [dict create]
    set out {}
    set keys [dict keys $G($root,where) [globQuote $prefix]*]
    if {[info exists ::qc::gradle::S($root,byFqn)]} {
        lappend keys {*}[dict keys $::qc::gradle::S($root,byFqn) [globQuote $prefix]*]
    }
    foreach k [lsort $keys] {
        set rest [string range $k [string length $base] end]
        set i [string first . $rest]
        if {$i < 0} {
            set w $lt$k
            set lbl $w
        } else {
            set w $lt$base[string range $rest 0 $i-1]
            set lbl "$w  (pacote)"
        }
        if {[dict exists $seen $w]} {continue}
        dict set seen $w 1
        lappend out [list $lbl $w ""]
        if {[llength $out] >= 300} {break}
    }
    return $out
}

# Depois de "::": tipos do Kawa, primitivos, aliases e classes do arquivo
# e, com um prefixo, as classes (com import).
proc qc::kawa::typeItems {root ctx prefix} {
    variable types
    variable prims
    if {[string first . $prefix] >= 0} {return [fqnItems $root $prefix]}
    set out {}
    set names [concat $prims [dict keys $types] [dict keys [dict get $ctx imp]] \
        [dict keys [dict get $ctx cls]]]
    foreach n [lsort -unique $names] {
        if {[string match $prefix* $n]} {lappend out [list $n $n ""]}
    }
    if {[string is upper -strict [string index $prefix 0]]} {
        set have [dict create]
        foreach x $out {dict set have [lindex $x 0] 1}
        foreach x [classItems $root $ctx $prefix] {
            if {![dict exists $have [lindex $x 0]]} {lappend out $x}
        }
    }
    return $out
}

# Contexto do editor atual na posição idx: {ctx deslocamento}.
proc qc::kawa::edContext {root idx} {
    set ed $::qc::ed
    set text [$ed get 1.0 end-1c]
    set off [$ed count -chars 1.0 $idx]
    return [list [context $root $text $off] $off]
}

# --- imports --------------------------------------------------------------------

# Acrescenta fqn ao (import (class pacote ...)) do pacote, se houver; senão
# um (import (class pacote Nome)) depois do último import (ou no começo,
# depois dos comentários e do module-name).
proc qc::kawa::addImport {fqn} {
    set ed $::qc::ed
    set text [$ed get 1.0 end-1c]
    set root [currentRoot]
    set ctx [context $root $text 0]
    set short [regsub {^.*\.} $fqn {}]
    set pkg [regsub {\.[^.]*$} $fqn {}]
    switch -- [visible $ctx $fqn] {
        1 {return}
        -1 {error "Já há outro $short no arquivo"}
    }
    set P [::qc::reQuote $pkg]
    set imps {}
    foreach m [regexp -all -inline -indices -- {\(import(?=[\s)])} $text] {
        set a [lindex $m 0]
        set ls [string last \n $text $a]
        if {[string first ";" [string range $text $ls+1 $a]] >= 0} {continue}
        set it [parseAt $text $a]
        lappend imps $it
        foreach sp [lrange [lindex $it 1] 1 end] {
            if {
                [lindex $sp 0] eq "l" && [lindex $sp 1 0 1] eq "class"
                && [lindex $sp 1 1 1] eq $pkg
            } {
                $ed insert "1.0 + [lindex $sp 3] chars" " $short"
                set ::qc::status "import $fqn"
                return
            }
        }
    }
    set line "(import (class $pkg $short))"
    if {[llength $imps]} {
        set it [lindex $imps end]
        set a [lindex $it 2]
        set ls [string last \n $text $a]
        set ind [string range $text $ls+1 $a-1]
        if {[string trim $ind] ne ""} {set ind ""}
        $ed insert "1.0 + [expr {[lindex $it 3] + 1}] chars" "\n$ind$line"
    } else {
        # depois do #!, dos comentários do começo e do module-name
        set lines [split $text \n]
        set at 0
        set k 0
        set code 0
        foreach l $lines {
            incr k
            if {[regexp {^\s*(?:;|#!|$)} $l]} {continue}
            if {[regexp {^\((?:module-name|module-compile-options|module-static)[\s)]} $l]} {
                set at $k
                continue
            }
            set code 1
            break
        }
        if {!$at && !$code} {
            $ed insert "end-1c" [expr {[string trim $text] eq "" ? "$line\n" : "\n$line\n"}]
        } elseif {!$at} {
            # primeira linha de código (a linha em branco depois dos
            # comentários fica onde está)
            set at [expr {$k - 1}]
            set txt "$line\n"
            if {[string trim [lindex $lines $at]] ne ""} {append txt \n}
            $ed insert [expr {$at + 1}].0 $txt
        } else {
            $ed insert "$at.0 lineend" "\n$line"
        }
    }
    set ::qc::status "import $fqn"
}

# --- dica e F12 -------------------------------------------------------------------

# Lista em volta de off cujo primeiro item contém off: número de argumentos.
proc qc::kawa::argCount {items off} {
    set n -1
    foreach L [pathTo $items $off] {
        set f [lindex $L 1 0]
        if {[lindex $f 2] <= $off && $off <= [lindex $f 3]} {set n [expr {[llength [lindex $L 1]] - 1}]}
    }
    return $n
}

# --- ganchos do Scheme (Kawa) -------------------------------------------------------

namespace eval qc::lang::scheme-kawa {}

# Palavras sem ":" (dono:membro são duas, para o completar e o F12); os
# membros abrem depois de "nome:", "(expr):" e "::".
apply {
    {} {
        upvar #0 ::qc::L(scheme-kawa) d
        if {![info exists d]} {return}
        set tk {}
        foreach {k v} [dict get $d tokens] {
            if {$k eq "word"} {set v {[^][\s(){}"';`,|#:][^][\s(){}"';`,|:]*}}
            lappend tk $k $v
        }
        dict set d tokens $tk
        dict set d acTrigger {(?:[^][\s(){}"';`,|:]|[])"]):$|::$}
    }
}

proc qc::lang::scheme-kawa::tabActive {} {
    set root [::qc::kawa::currentRoot]
    if {$root ne ""} {::qc::kawa::ensure $root}
}

proc qc::lang::scheme-kawa::acMembers {before} {
    set type [regexp {::$} $before]
    if {!$type && ![regexp {(?:[^][\s(){}"';`,|:]|[])"]):$} $before]} {return {}}
    set root [::qc::kawa::currentRoot]
    ::qc::kawa::ensure $root
    lassign [::qc::kawa::edContext $root "insert linestart +[string length $before]c"] ctx off
    if {$type} {return [::qc::kawa::typeItems $root $ctx [::qc::acPrefix]]}
    set r [::qc::kawa::ownerType $ctx $off]
    if {$r eq ""} {return {}}
    lassign $r t call
    return [::qc::kawa::items $root $t $call]
}

# Nomes de classes (maiúscula, ou qualificados) e os do define-record-type.
proc qc::lang::scheme-kawa::acMore {prefix} {
    set out [::qc::lang::scheme::acMore $prefix]
    if {$prefix eq ""} {return $out}
    set p [string trimleft $prefix <]
    if {[string first . $p] < 0 && ![string is upper -strict [string index $p 0]]} {return $out}
    set root [::qc::kawa::currentRoot]
    ::qc::kawa::ensure $root
    if {[string first . $p] >= 0} {
        lappend out {*}[::qc::kawa::fqnItems $root $prefix]
    } elseif {$p eq $prefix} {
        set ctx [::qc::kawa::context $root [$::qc::ed get 1.0 end-1c] 0]
        lappend out {*}[::qc::kawa::classItems $root $ctx $prefix]
    }
    return $out
}

# Alt+Enter: (import (class pacote Nome)) da classe no cursor.
proc qc::lang::scheme-kawa::importName {word at} {
    upvar #0 ::qc::gradle::G G
    set root [::qc::kawa::currentRoot]
    ::qc::kawa::ensure $root
    set ctx [::qc::kawa::context $root [$::qc::ed get 1.0 end-1c] 0]
    set fqns {}
    foreach {short items} [::qc::gradle::candidates $root [::qc::kawa::globQuote $word]] {
        foreach it $items {
            set fqn [lindex $it 0]
            switch -- [::qc::kawa::visible $ctx $fqn] {
                1 {set ::qc::status "$word já está visível ($fqn)"; return}
                -1 {
                    set ::qc::status "$word já se refere a outra classe no arquivo"
                    return
                }
            }
            lappend fqns $fqn
        }
    }
    if {![llength $fqns]} {
        if {[info exists G($root,state)] && $G($root,state) eq "running"} {
            set ::qc::status "O classpath ainda está sendo lido; tente de novo em instantes"
        } else {
            set ::qc::status "Classe $word não encontrada no classpath"
        }
        return
    }
    if {[llength $fqns] == 1} {
        ::qc::atomic [list ::qc::kawa::addImport [lindex $fqns 0]]
        return
    }
    set ed $::qc::ed
    set m .imppop
    destroy $m
    menu $m -tearoff 0
    foreach fqn $fqns {
        $m add command -label $fqn \
            -command [list ::qc::atomic [list ::qc::kawa::addImport $fqn]]
    }
    set bb [$ed bbox $at]
    if {![llength $bb]} {set bb {0 0 0 0}}
    tk_popup $m [expr {[winfo rootx $ed] + [lindex $bb 0]}] \
        [expr {[winfo rooty $ed] + [lindex $bb 1] + [lindex $bb 3]}]
}

# hook defsAt (dica e F12): "dono:membro" pelos membros do tipo do dono;
# nomes de classe (importados, qualificados, depois de "::") pelo fonte da
# classe. O resto fica com a busca normal ("-").
proc qc::lang::scheme-kawa::defsAt {name at} {
    set root [::qc::kawa::currentRoot]
    ::qc::kawa::ensure $root
    lassign [::qc::kawa::edContext $root $at] ctx off
    set text [dict get $ctx text]
    set prev [string range $text $off-2 $off-1]
    if {[string index $prev end] eq ":" && $prev ne "::"} {
        set r [::qc::kawa::ownerType $ctx $off]
        if {$r eq ""} {return -}
        lassign $r t call
        if {$name in {new class} && [lindex $t 0] eq "S"} {
            return [list [::qc::jvm::classDef $root [lindex $t 1]]]
        }
        set ms [lmap m [::qc::jvm::members $root $t] {
            if {[lindex $m 0] ne $name || [lindex $m 7]} {continue}
            set m
        }]
        if {![llength $ms]} {return -}
        # chamada: as sobrecargas com o número de argumentos
        set n [::qc::kawa::argCount [dict get $ctx cur] $off]
        if {$call && $n >= 0} {
            set same [lmap m $ms {
                set k [llength [lindex $m 3]]
                if {
                    [lindex $m 1] ne "method" || !($k == $n || ([lindex $t 0] eq "S"
                            && ![lindex $m 2] && $k == $n - 1))
                } {
                    continue
                }
                set m
            }]
            if {[llength $same]} {set ms $same}
        }
        return [lmap m [lrange $ms 0 5] {::qc::jvm::memberDef $root $m}]
    }
    set bare [string trimright [string trimleft $name <] >]
    # (import (class pacote Nome ...))
    set path [::qc::kawa::pathTo [dict get $ctx cur] $off]
    set L [lindex $path end]
    if {[lindex $L 1 0 1] eq "class" && [lindex [lindex $path end-1] 1 0 1] eq "import"} {
        set f [lindex $L 1 1 1].$bare
        if {[::qc::jvm::known $root $f]} {return [list [::qc::jvm::classDef $root $f]]}
        return -
    }
    # variáveis e aliases do arquivo ficam com a busca normal
    if {[::qc::kawa::binding $ctx $bare $off] ne ""} {return -}
    if {$prev ne "::" && [dict exists [dict get $ctx al] $bare]} {return -}
    if {
        $prev ne "::" && [string first . $bare] < 0
        && ![string is upper -strict [string index $bare 0]]
    } {
        return -
    }
    set t [::qc::kawa::resolveType $ctx $bare]
    while {[lindex $t 0] eq "A"} {set t [lindex $t 1]}
    if {[lindex $t 0] ne "C"} {return -}
    return [list [::qc::jvm::classDef $root [lindex $t 1]]]
}
