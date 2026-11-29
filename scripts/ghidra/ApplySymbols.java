// ApplySymbols.java — renombra funciones desde un CSV de símbolos.
//
// CSV esperado (salida de scripts/kenshi_symbols.py):
//   rva_hex,rva_dec,class,function,in_br
//
// Uso:
//   analyzeHeadless <proj> <name> -process <bin> \
//     -scriptPath <repo>\scripts\ghidra -postScript ApplySymbols.java <symbols.csv>

import ghidra.app.script.GhidraScript;
import ghidra.program.model.address.Address;
import ghidra.program.model.listing.Function;
import ghidra.program.model.symbol.SourceType;

import java.io.BufferedReader;
import java.io.FileReader;
import java.nio.charset.StandardCharsets;

public class ApplySymbols extends GhidraScript {

    @Override
    public void run() throws Exception {
        String[] args = getScriptArgs();
        if (args.length < 1) {
            printerr("uso: ApplySymbols.java <symbols.csv>");
            return;
        }

        int renamed = 0, noFunction = 0, skipped = 0;
        try (BufferedReader br = new BufferedReader(new FileReader(args[0], StandardCharsets.UTF_8))) {
            br.readLine(); // cabecera
            String line;
            while ((line = br.readLine()) != null) {
                String[] p = line.split(",");
                if (p.length < 5 || !"1".equals(p[4].trim())) {
                    continue;
                }
                if (p[3].isBlank() || "?".equals(p[3].trim())) {
                    skipped++;
                    continue;
                }
                long off;
                try {
                    off = Long.parseLong(p[0].replace("0x", "").replace("0X", ""), 16);
                } catch (NumberFormatException e) {
                    skipped++;
                    continue;
                }

                Address addr = currentProgram.getImageBase().add(off);
                Function f = getFunctionAt(addr);
                if (f == null) {
                    f = getFunctionContaining(addr);
                }
                if (f == null) {
                    noFunction++;
                    continue;
                }

                String name = (p[2] + "__" + p[3]).replaceAll("[^A-Za-z0-9_]", "_");
                if (name.length() > 120) {
                    name = name.substring(0, 120);
                }
                f.setName(name, SourceType.USER_DEFINED);
                renamed++;
            }
        }

        println("ApplySymbols: " + renamed + " renombradas, "
                + noFunction + " sin funcion, " + skipped + " omitidas");
    }
}
