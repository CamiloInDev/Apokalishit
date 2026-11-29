// DumpDecomp.java — Volca el pseudocódigo de todas las funciones de un programa.
//
// Uso (headless):
//   analyzeHeadless <proj> <name> -import <bin> \
//     -scriptPath <repo>\scripts\ghidra -postScript DumpDecomp.java <salida>
//
// Genera un .c por función + _index.tsv (dirección, nombre, archivo).
// Requisito: Ghidra 11+/12, JDK 21+.

import ghidra.app.decompiler.DecompInterface;
import ghidra.app.decompiler.DecompileResults;
import ghidra.app.script.GhidraScript;
import ghidra.program.model.listing.Function;
import ghidra.program.model.listing.FunctionIterator;

import java.io.File;
import java.io.PrintWriter;

public class DumpDecomp extends GhidraScript {

    @Override
    public void run() throws Exception {
        String[] args = getScriptArgs();
        File outDir = new File(args.length > 0 ? args[0] : "decomp");
        if (!outDir.exists() && !outDir.mkdirs()) {
            printerr("No se pudo crear: " + outDir);
            return;
        }

        DecompInterface ifc = new DecompInterface();
        if (!ifc.openProgram(currentProgram)) {
            printerr("openProgram fallo");
            return;
        }

        FunctionIterator it = currentProgram.getFunctionManager().getFunctions(true);
        PrintWriter index = new PrintWriter(new File(outDir, "_index.tsv"), "UTF-8");
        index.println("address\tname\tsize\tfile");

        int done = 0, failed = 0;
        while (it.hasNext() && !monitor.isCancelled()) {
            Function f = it.next();
            if (f.isThunk() || f.isExternal()) {
                continue;
            }
            DecompileResults res = ifc.decompileFunction(f, 60, monitor);
            if (!res.decompileCompleted() || res.getDecompiledFunction() == null) {
                failed++;
                continue;
            }
            String safe = f.getName().replaceAll("[^A-Za-z0-9_.-]", "_");
            String file = String.format("%s_%08x.c", safe, f.getEntryPoint().getOffset());
            try (PrintWriter pw = new PrintWriter(new File(outDir, file), "UTF-8")) {
                pw.println("// " + f.getName() + " @ " + f.getEntryPoint());
                pw.println(res.getDecompiledFunction().getC());
            }
            index.println(f.getEntryPoint() + "\t" + f.getName() + "\t" + f.getBody().getNumAddresses() + "\t" + file);
            done++;
        }

        index.close();
        ifc.dispose();
        println("DumpDecomp: " + done + " funciones volcadas, " + failed + " fallidas -> " + outDir);
    }
}
