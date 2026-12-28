import com.ohos.hapsigntool.HapSignTool;
import java.io.OutputStream;
import java.io.PrintStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyStore;
import java.util.Arrays;
import java.util.Collections;

// Java source-file mode keeps the password out of PowerShell, process
// arguments, environment variables and temporary files.
class SignHap {
    public static void main(String[] args) {
        PrintStream sink = new PrintStream(OutputStream.nullOutputStream());
        System.setOut(sink);
        System.setErr(sink);
        int status = 1;
        try {
            Path dir = Path.of("signing");
            Path store = dir.resolve("t3debug.p12");
            String password = Files.readString(dir.resolve("keystore.pwd"))
                    .replaceFirst("^\uFEFF", "").replaceFirst("[\\r\\n]+$", "");
            if (password.isEmpty()) throw new IllegalArgumentException();
            char[] pin = password.toCharArray();
            KeyStore keys;
            try {
                keys = KeyStore.getInstance(store.toFile(), pin);
            } finally {
                Arrays.fill(pin, '\0');
            }
            String alias = null;
            for (String name : Collections.list(keys.aliases())) {
                if (keys.isKeyEntry(name)) {
                    if (alias != null) throw new IllegalArgumentException();
                    alias = name;
                }
            }
            if (alias == null) throw new IllegalArgumentException();
            status = 2;
            if (HapSignTool.processCmd(new String[] {
                    "sign-app", "-mode", "localSign", "-keyAlias", alias,
                    "-keyPwd", password, "-keystorePwd", password, "-keystoreFile", store.toString(),
                    "-appCertFile", dir.resolve("t3-debug.cer").toString(),
                    "-profileFile", dir.resolve("t3-debug-profile.p7b").toString(),
                    "-signAlg", "SHA256withECDSA", "-compatibleVersion", "15",
                    "-inFile", args[0], "-outFile", args[1]
            })) status = 0;
        } catch (Exception ignored) {
            // Never propagate signer diagnostics or the input parameters.
        }
        System.exit(status);
    }
}
