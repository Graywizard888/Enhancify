import java.io.*;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.channels.FileChannel;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.util.*;

/**
 * Minimal zipalign for Enhancify: aligns stored (uncompressed) entries of a zip/apk, 4 bytes by default and, with
 * -P <kb>, uncompressed .so files to a page size (16 for 16 KB devices). Usage mirrors the Android tool:
 *   java -jar ZipAlign.jar [-f] [-P <pagesize_kb>] [-v] <align> in.zip out.zip
 * Runs on any JVM, so it works where the static native zipalign cannot be started (e.g. Shellterm).
 * Existing signing blocks are dropped; sign the output afterwards (Enhancify does).
 */
public final class ZipAlign {
    private static final int LFH_SIG = 0x04034b50, CEN_SIG = 0x02014b50, EOCD_SIG = 0x06054b50, EOCD64_LOC_SIG = 0x07064b50;
    private static final int ALIGN_EXTRA_ID = 0xD935;

    private record Entry(byte[] cen, long lfhOffset, int method, String name) {}

    public static void main(String[] args) {
        boolean force = false, verbose = false;
        int pageKb = 0, i = 0;
        for (; i < args.length && args[i].startsWith("-"); i++) {
            switch (args[i]) {
                case "-f" -> force = true;
                case "-v" -> verbose = true;
                case "-p", "-z" -> { }
                case "-P" -> pageKb = Integer.parseInt(args[++i]);
                default -> usage();
            }
        }
        if (args.length - i != 3) usage();
        int align = Integer.parseInt(args[i]);
        Path in = Paths.get(args[i + 1]), out = Paths.get(args[i + 2]);
        if (align <= 0 || (pageKb != 0 && Integer.bitCount(pageKb) != 1)) usage();
        try {
            if (Files.exists(out) && !force && Files.size(out) > 0) throw new IOException("Output file '" + out + "' exists");
            align(in, out, align, pageKb * 1024, verbose);
        } catch (Exception e) {
            System.err.println("ERROR: " + e.getMessage());
            try { Files.deleteIfExists(out); } catch (IOException ignored) { }
            System.exit(1);
        }
    }

    private static void usage() {
        System.err.println("Usage: zipalign [-f] [-P <pagesize_kb>] [-v] <align> infile.zip outfile.zip");
        System.exit(2);
    }

    private static int u16(ByteBuffer b, int o) { return b.getShort(o) & 0xFFFF; }
    private static long u32(ByteBuffer b, int o) { return b.getInt(o) & 0xFFFFFFFFL; }

    static void align(Path in, Path out, int align, int pageAlign, boolean verbose) throws IOException {
        try (FileChannel src = FileChannel.open(in, StandardOpenOption.READ)) {
            long size = src.size();
            if (size < 22) throw new IOException("Not a zip file");
            // End of central directory: last 64 KiB + 22 bytes.
            int tail = (int) Math.min(size, 65557);
            ByteBuffer t = ByteBuffer.allocate(tail).order(ByteOrder.LITTLE_ENDIAN);
            src.read(t, size - tail);
            int eocd = -1;
            for (int p = tail - 22; p >= 0; p--) {
                if (t.getInt(p) == EOCD_SIG && p + 22 + u16(t, p + 20) == tail) { eocd = p; break; }
            }
            if (eocd < 0) throw new IOException("End of central directory not found");
            if (eocd >= 20 && t.getInt(eocd - 20) == EOCD64_LOC_SIG) throw new IOException("Zip64 archives are not supported");
            int count = u16(t, eocd + 10);
            long cenSize = u32(t, eocd + 12), cenOff = u32(t, eocd + 16);
            if (count == 0xFFFF || cenSize == 0xFFFFFFFFL || cenOff == 0xFFFFFFFFL) throw new IOException("Zip64 archives are not supported");
            byte[] comment = new byte[u16(t, eocd + 20)];
            t.position(eocd + 22).get(comment);

            ByteBuffer cen = ByteBuffer.allocate((int) cenSize).order(ByteOrder.LITTLE_ENDIAN);
            while (cen.hasRemaining()) if (src.read(cen, cenOff + cen.position()) < 0) throw new IOException("Truncated central directory");
            List<Entry> entries = new ArrayList<>(count);
            int p = 0;
            for (int n = 0; n < count; n++) {
                if (p + 46 > cen.capacity() || cen.getInt(p) != CEN_SIG) throw new IOException("Bad central directory");
                int nl = u16(cen, p + 28), el = u16(cen, p + 30), cl = u16(cen, p + 32), len = 46 + nl + el + cl;
                byte[] raw = new byte[len];
                cen.position(p).get(raw);
                String name = new String(raw, 46, nl, StandardCharsets.UTF_8);
                entries.add(new Entry(raw, u32(cen, p + 42), u16(cen, p + 10), name));
                p += len;
            }
            List<Entry> byOffset = new ArrayList<>(entries);
            byOffset.sort(Comparator.comparingLong(Entry::lfhOffset));

            Path tmp = out.resolveSibling(out.getFileName() + ".tmp" + System.nanoTime());
            Map<Entry, Long> newOffsets = new IdentityHashMap<>();
            try (FileChannel dst = FileChannel.open(tmp, StandardOpenOption.CREATE_NEW, StandardOpenOption.WRITE)) {
                long pos = 0;
                for (int n = 0; n < byOffset.size(); n++) {
                    Entry e = byOffset.get(n);
                    long start = e.lfhOffset();
                    long end = n + 1 < byOffset.size() ? byOffset.get(n + 1).lfhOffset() : cenOff;
                    ByteBuffer h = ByteBuffer.allocate(30).order(ByteOrder.LITTLE_ENDIAN);
                    if (start + 30 > end) throw new IOException("Bad entry layout: " + e.name());
                    src.read(h, start);
                    if (h.getInt(0) != LFH_SIG) throw new IOException("Bad local header: " + e.name());
                    int nl = u16(h, 26), el = u16(h, 28);
                    byte[] name = new byte[nl], extra = new byte[el];
                    src.read(ByteBuffer.wrap(name), start + 30);
                    src.read(ByteBuffer.wrap(extra), start + 30 + nl);
                    long dataStart = start + 30 + nl + el;
                    if (dataStart > end) throw new IOException("Bad entry layout: " + e.name());

                    byte[] keep = stripAlignExtra(extra);
                    int a = 0;
                    if (e.method() == 0 && !e.name().endsWith("/")) a = (pageAlign > 0 && e.name().endsWith(".so")) ? pageAlign : align;
                    int pad = 0;
                    if (a > 1) pad = (int) ((a - ((pos + 30 + nl + keep.length) % a)) % a);
                    byte[] ex = withPadding(keep, pad, a);
                    h.putShort(28, (short) ex.length);
                    h.position(0);
                    newOffsets.put(e, pos);
                    pos += write(dst, h) + write(dst, ByteBuffer.wrap(name)) + write(dst, ByteBuffer.wrap(ex));
                    long left = end - dataStart, from = dataStart;
                    while (left > 0) { long c = src.transferTo(from, left, dst); if (c <= 0) throw new IOException("Copy failed"); from += c; left -= c; pos += c; }
                    if (verbose && a > 1) System.out.println((pos - (end - dataStart)) % a == 0 ? "  " + e.name() + " (OK)" : "  " + e.name() + " (BAD)");
                }
                long newCen = pos;
                for (Entry e : entries) {
                    ByteBuffer c = ByteBuffer.wrap(e.cen()).order(ByteOrder.LITTLE_ENDIAN);
                    c.putInt(42, newOffsets.get(e).intValue());
                    pos += write(dst, c);
                }
                ByteBuffer eo = ByteBuffer.allocate(22 + comment.length).order(ByteOrder.LITTLE_ENDIAN);
                eo.putInt(EOCD_SIG).putShort((short) 0).putShort((short) 0).putShort((short) count).putShort((short) count)
                  .putInt((int) (pos - newCen)).putInt((int) newCen).putShort((short) comment.length).put(comment).flip();
                write(dst, eo);
            } catch (IOException | RuntimeException ex) {
                Files.deleteIfExists(tmp);
                throw ex;
            }
            Files.move(tmp, out, StandardCopyOption.REPLACE_EXISTING);
        }
    }

    private static int write(FileChannel ch, ByteBuffer b) throws IOException {
        int n = b.remaining();
        while (b.hasRemaining()) ch.write(b);
        return n;
    }

    /** The extra field without zipalign's own padding record (id 0xD935), so aligning twice gives the same file. */
    private static byte[] stripAlignExtra(byte[] extra) {
        ByteArrayOutputStream o = new ByteArrayOutputStream(extra.length);
        int p = 0;
        while (p + 4 <= extra.length) {
            int id = (extra[p] & 0xFF) | (extra[p + 1] & 0xFF) << 8, len = (extra[p + 2] & 0xFF) | (extra[p + 3] & 0xFF) << 8;
            if (p + 4 + len > extra.length) { o.write(extra, p, extra.length - p); p = extra.length; break; }
            if (id != ALIGN_EXTRA_ID) o.write(extra, p, 4 + len);
            p += 4 + len;
        }
        // Trailing bytes that are not a complete record (plain zero padding) are dropped as well.
        return o.toByteArray();
    }

    private static byte[] withPadding(byte[] keep, int pad, int align) {
        if (pad == 0) return keep;
        byte[] r = Arrays.copyOf(keep, keep.length + pad);
        if (pad >= 6) {
            int p = keep.length;
            r[p] = (byte) 0x35; r[p + 1] = (byte) 0xD9;
            r[p + 2] = (byte) (pad - 4); r[p + 3] = (byte) ((pad - 4) >> 8);
            r[p + 4] = (byte) align; r[p + 5] = (byte) (align >> 8);
        }
        return r;
    }
}
