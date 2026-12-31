import java.awt.*;
import java.awt.geom.*;
import java.awt.image.BufferedImage;
import java.io.*;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.file.*;
import java.util.List;
import javax.imageio.ImageIO;

/** Generates the independent launcher mark. No input artwork is required. */
public class FoldMark {
    static Color color(int rgb) { return new Color(rgb); }
    static Path2D.Double path(double... xy) {
        Path2D.Double p = new Path2D.Double();
        p.moveTo(xy[0], xy[1]);
        for (int i = 2; i < xy.length; i += 2) p.lineTo(xy[i], xy[i+1]);
        return p;
    }
    static void draw(Graphics2D g, String style) {
        g.setRenderingHint(RenderingHints.KEY_ANTIALIASING, RenderingHints.VALUE_ANTIALIAS_ON);
        g.setRenderingHint(RenderingHints.KEY_RENDERING, RenderingHints.VALUE_RENDER_QUALITY);
        g.setPaint(new GradientPaint(70,0,color(0x332a41),425,485,color(0x141522)));
        int corner = style.equals("round") ? 206 : 0;
        g.fillRoundRect(0,0,512,512,corner,corner);
        if (style.equals("adaptive") || style.equals("maskable")) {
            final double scale = style.equals("adaptive") ? .73 : .87;
            g.translate(256*(1-scale),256*(1-scale));
            g.scale(scale,scale);
        }
        g.translate(-11,0);
        g.setPaint(new GradientPaint(120,118,color(0xffb587),166,395,color(0xff6968)));
        g.fill(new RoundRectangle2D.Double(107,113,68,286,66,66));
        g.setStroke(new BasicStroke(70,BasicStroke.CAP_ROUND,BasicStroke.JOIN_ROUND));
        g.setPaint(new GradientPaint(229,261,color(0xd94366),352,378,color(0xff7964)));
        g.draw(path(226,256,348,365));
        g.setPaint(new GradientPaint(223,273,color(0xff766d),353,116,color(0xffcf92)));
        g.draw(path(226,256,348,147));
        Path2D.Double p = path(341,223);
        p.curveTo(341,210,351,204,362,210);
        p.lineTo(425,246);
        p.curveTo(435,252,435,260,425,266);
        p.lineTo(362,302);
        p.curveTo(351,308,341,302,341,289);
        p.closePath();
        g.setColor(color(0xfff6ec));
        g.fill(p);
    }
    static byte[] png(int n,String style) throws Exception {
        boolean opaque = !style.equals("round");
        int type = opaque ? BufferedImage.TYPE_INT_RGB : BufferedImage.TYPE_INT_ARGB;
        BufferedImage im = new BufferedImage(n,n,type);
        Graphics2D g = im.createGraphics();
        g.scale(n/512.0,n/512.0);
        draw(g,style);
        g.dispose();
        ByteArrayOutputStream bytes = new ByteArrayOutputStream();
        ImageIO.write(im,"png",bytes);
        return bytes.toByteArray();
    }
    static byte[] ico() throws Exception {
        int[] sizes = {16,24,32,48,64,128,256};
        ByteBuffer header = ByteBuffer.allocate(6+16*sizes.length).order(ByteOrder.LITTLE_ENDIAN);
        header.putShort((short)0).putShort((short)1).putShort((short)sizes.length);
        ByteArrayOutputStream data = new ByteArrayOutputStream();
        for (int n: sizes) {
            byte[] b = png(n,"round");
            header.put((byte)n).put((byte)n).putShort((short)0);
            header.putShort((short)1).putShort((short)32).putInt(b.length).putInt(header.capacity()+data.size());
            data.write(b);
        }
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        out.write(header.array());
        out.write(data.toByteArray());
        return out.toByteArray();
    }
    public static void main(String[] args) throws Exception {
        final Path output = Path.of(args[1]).toAbsolutePath().normalize();
        List<String> jobs = Files.readAllLines(Path.of(args[0]));
        for (String line : jobs) {
            String[] spec = line.split(" ",3);
            Path out = output.resolve(spec[2]).normalize();
            if (!out.startsWith(output)) throw new IllegalArgumentException();
            Files.createDirectories(out.getParent());
            byte[] b = spec[1].equals("ico") ? ico() : png(Integer.parseInt(spec[0]),spec[1]);
            Files.write(out,b);
        }
    }
}
