package com.ninebolt.atlas

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ColorFilter
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.PixelFormat
import android.graphics.RadialGradient
import android.graphics.Rect
import android.graphics.Shader
import android.graphics.drawable.Drawable
import android.graphics.drawable.GradientDrawable
import java.io.File

/** The frosted-glass look: soft wallpaper blobs behind milky, see-through panels. */
object Look {
    val wallpapers = listOf("wick", "flame", "live", "aurora", "dusk", "ember", "ocean", "forest", "sunset", "rose", "mint", "midnight", "black")

    private class Blob(val x: Float, val y: Float, val rx: Float, val ry: Float, val color: Int)
    private class Set(val bg: Int, val blobs: List<Blob>)

    private fun c(hex: String) = Color.parseColor(hex)
    private fun b(x: Double, y: Double, rx: Double, ry: Double, col: String) = Blob(x.toFloat(), y.toFloat(), rx.toFloat(), ry.toFloat(), c(col))

    // Same sets as every other Atlas.
    private val sets = mapOf(
        "wick" to Set(c("#0A0807"), listOf(b(.50, .10, .55, .40, "#6A3510"), b(.88, .65, .40, .32, "#3A1D0C"), b(.15, .95, .50, .35, "#2A160B"))),
        "aurora" to Set(c("#DFE7EE"), listOf(b(.78, .08, .34, .26, "#FFFBE8"), b(.10, .22, .42, .32, "#A7CBE8"), b(.92, .55, .36, .30, "#86B38A"), b(.08, .75, .40, .30, "#6F9F78"), b(.60, 1.0, .50, .30, "#C9B49A"))),
        "dusk" to Set(c("#D9D2EA"), listOf(b(.78, .14, .38, .28, "#FFD6A5"), b(.18, .30, .45, .35, "#B8A9E0"), b(.85, .70, .40, .32, "#E6A8C8"), b(.25, 1.0, .55, .35, "#7D6BB3"))),
        "ember" to Set(c("#EFD9C3"), listOf(b(.80, .12, .40, .30, "#FFF1C9"), b(.15, .35, .45, .35, "#F2B880"), b(.88, .72, .40, .32, "#E08E6D"), b(.30, 1.0, .55, .35, "#B5714F"))),
        "ocean" to Set(c("#CFE2F1"), listOf(b(.75, .10, .40, .30, "#FFFFFF"), b(.15, .25, .45, .35, "#8FC3EA"), b(.90, .65, .40, .32, "#5F9FD6"), b(.30, 1.0, .55, .35, "#3F7FB8"))),
        "forest" to Set(c("#D7E6D3"), listOf(b(.78, .10, .40, .30, "#FFFBE6"), b(.12, .40, .42, .34, "#7FB07A"), b(.90, .62, .38, .30, "#5E9A6B"), b(.35, 1.0, .55, .38, "#3F7A4F"))),
        "sunset" to Set(c("#F6D7C3"), listOf(b(.80, .10, .45, .32, "#FFE9A8"), b(.15, .30, .45, .35, "#F59E8B"), b(.90, .65, .40, .32, "#E2779A"), b(.30, 1.0, .55, .35, "#8E6BBF"))),
        "rose" to Set(c("#F3DCE3"), listOf(b(.78, .10, .45, .32, "#FFF4F6"), b(.12, .32, .45, .35, "#F2B5C6"), b(.90, .65, .40, .32, "#D98BA5"), b(.30, 1.0, .55, .35, "#B76E8C"))),
        "mint" to Set(c("#D9EFE8"), listOf(b(.78, .10, .45, .32, "#F7FFF9"), b(.12, .35, .45, .35, "#9ED9C3"), b(.90, .62, .40, .32, "#6CC2A8"), b(.32, 1.0, .55, .35, "#3E9C86"))),
        "midnight" to Set(c("#12172B"), listOf(b(.20, .15, .45, .32, "#3B4A8C"), b(.85, .60, .40, .30, "#5B3F8C"), b(.30, .95, .50, .35, "#1F5C7A"))),
        "black" to Set(c("#1F2227"), listOf(b(.20, .15, .40, .30, "#6B7280"), b(.85, .60, .35, .28, "#4B5563"), b(.30, .95, .50, .35, "#374151")))
    )

    /** The live wallpaper only moves while the home page is showing. */
    @Volatile var animate = true

    fun isDark(wp: String) = wp == "wick" || wp == "flame" || wp == "black" || wp == "photo" || wp == "midnight"
    fun base(wp: String) = set(wp).bg
    private fun set(wp: String) = sets[if (wp == "flame") "wick" else wp] ?: sets.getValue("aurora")

    // Text and panel colors for the current wallpaper.
    fun fg(wp: String) = if (isDark(wp)) Color.WHITE else c("#1D1F23")
    fun dim(wp: String) = if (isDark(wp)) Color.argb(204, 255, 255, 255) else c("#5D636B")
    fun frost(wp: String) = if (isDark(wp)) Color.argb(46, 255, 255, 255) else Color.argb(64, 255, 255, 255)
    fun frost2(wp: String) = if (isDark(wp)) Color.argb(66, 255, 255, 255) else Color.argb(115, 255, 255, 255)
    fun rim(wp: String) = if (isDark(wp)) Color.argb(64, 255, 255, 255) else Color.argb(217, 255, 255, 255)
    /** Button and highlight color. The same keys as every other Wick; orange (the flame) is the default. */
    val accents = linkedMapOf("orange" to "#F08C00", "blue" to "#2F6BFF", "purple" to "#8B6CF6", "green" to "#23A64A", "pink" to "#F0365A", "white" to "#1D1F23")
    var accent = Color.parseColor("#F08C00")
    fun setAccent(key: String?) { accent = Color.parseColor(accents[key] ?: accents.getValue("orange")) }

    fun glass(ctx: Context, wp: String, radius: Int, strong: Boolean = false) = GradientDrawable().apply {
        setColor(if (strong) frost2(wp) else frost(wp))
        setStroke(ctx.dp(1), rim(wp))
        cornerRadius = ctx.dp(radius).toFloat()
    }

    fun solid(ctx: Context, color: Int, radius: Int) = GradientDrawable().apply { setColor(color); cornerRadius = ctx.dp(radius).toFloat() }

    fun photoFile(ctx: Context) = File(ctx.filesDir, "wallpaper.jpg")

    /**
     * The wallpaper as a drawable. Gradients are painted once into a small bitmap (a quarter of the screen)
     * and stretched with filtering, which looks the same as full size (they're soft anyway) and costs little memory.
     */
    fun drawable(ctx: Context, wp: String, w: Int, h: Int): Drawable {
        if (wp == "photo") photo(ctx, w, h)?.let { return it }
        if (wp == "live" || wp == "flame") return Live(maxOf(64, w / 6), maxOf(64, h / 6), wp == "flame")
        val set = set(wp)
        val bw = maxOf(64, w / 4); val bh = maxOf(64, h / 4)
        val bmp = Bitmap.createBitmap(bw, bh, Bitmap.Config.ARGB_8888)
        paint(Canvas(bmp), set, bw.toFloat(), bh.toFloat())
        return Stretch(bmp, false)
    }

    /** A small preview tile of a wallpaper. */
    private val swatches = HashMap<String, Bitmap>()
    fun swatch(wp: String, size: Int): Bitmap = swatches.getOrPut("$wp/$size") {
        val set = set(wp)
        val bmp = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        paint(Canvas(bmp), set, size.toFloat(), size.toFloat())
        bmp
    }

    private fun paint(cv: Canvas, set: Set, w: Float, h: Float, t: Double = -1.0, flicker: Boolean = false) {
        cv.drawColor(set.bg)
        val p = Paint(Paint.ANTI_ALIAS_FLAG)
        for ((i, bl) in set.blobs.withIndex()) {
            // The live wallpaper drifts each light slowly around its spot.
            val dx = if (t < 0) 0f else (Math.sin(t + i * 1.3) * 0.08).toFloat()
            val dy = if (t < 0) 0f else (Math.cos(t * 0.8 + i * 1.3) * 0.06).toFloat()
            var cx = (bl.x + dx) * w; var cy = (bl.y + dy) * h; var r = bl.rx * w
            var col = bl.color
            if (flicker) {
                // The Wick wallpaper: the lights barely drift, and the main glow flickers like a candle.
                cx = (bl.x + dx * 0.4f) * w; cy = (bl.y + dy * 0.4f) * h
                if (i == 0) {
                    val f = 0.5 * Math.sin(t * 23.0) + 0.3 * Math.sin(t * 37.0 + 1.7) + 0.2 * Math.sin(t * 59.0 + 0.6)
                    r *= (1.0 + 0.06 * f).toFloat()
                    val a = (Color.alpha(col) * (0.86 + 0.14 * f)).toInt().coerceIn(0, 255)
                    col = (a shl 24) or (col and 0x00FFFFFF)
                }
            }
            val clear = col and 0x00FFFFFF
            val mid = (((Color.alpha(col) * 0.45).toInt()) shl 24) or (col and 0x00FFFFFF)
            val g = RadialGradient(cx, cy, r, intArrayOf(col, mid, clear), floatArrayOf(0f, .4f, .7f), Shader.TileMode.CLAMP)
            // Stretch the circle into the blob's ellipse.
            g.setLocalMatrix(Matrix().apply { setScale(1f, (bl.ry * h) / r, cx, cy) })
            p.shader = g
            cv.drawRect(0f, 0f, w, h, p)
        }
    }

    private fun photo(ctx: Context, w: Int, h: Int): Drawable? {
        val f = photoFile(ctx)
        if (!f.exists()) return null
        val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(f.path, o)
        var sample = 1
        while (o.outWidth / (sample * 2) >= w && o.outHeight / (sample * 2) >= h) sample *= 2
        val bmp = BitmapFactory.decodeFile(f.path, BitmapFactory.Options().apply { inSampleSize = sample; inPreferredConfig = Bitmap.Config.RGB_565 }) ?: return null
        return Stretch(bmp, true)
    }

    /** The animated wallpaper: redraws a tiny bitmap ~30 times a second, only while it's on screen. */
    private class Live(val bw: Int, val bh: Int, val flame: Boolean = false) : Drawable(), Runnable {
        private val bmp = Bitmap.createBitmap(bw, bh, Bitmap.Config.ARGB_8888)
        private val cv = Canvas(bmp)
        private val paint = Paint(Paint.FILTER_BITMAP_FLAG or Paint.DITHER_FLAG)
        private val src = Rect(0, 0, bw, bh)
        override fun draw(canvas: Canvas) {
            paint(cv, sets.getValue(if (flame) "wick" else "aurora"), bw.toFloat(), bh.toFloat(), android.os.SystemClock.uptimeMillis() / 9000.0, flame)
            canvas.drawBitmap(bmp, src, bounds, paint)
            if (isVisible && animate) scheduleSelf(this, android.os.SystemClock.uptimeMillis() + 33)
        }
        override fun run() = invalidateSelf()
        override fun setVisible(visible: Boolean, restart: Boolean): Boolean {
            if (!visible) unscheduleSelf(this)
            return super.setVisible(visible, restart)
        }
        override fun setAlpha(alpha: Int) { paint.alpha = alpha }
        override fun setColorFilter(cf: ColorFilter?) { paint.colorFilter = cf }
        @Deprecated("Deprecated in Java")
        override fun getOpacity() = PixelFormat.OPAQUE
    }

    /** Draws a bitmap filling the bounds (cropping like "cover"), optionally slightly darkened for photos. */
    private class Stretch(val bmp: Bitmap, val cover: Boolean) : Drawable() {
        private val paint = Paint(Paint.FILTER_BITMAP_FLAG or Paint.DITHER_FLAG)
        private val dimPaint = Paint().apply { color = Color.argb(46, 0, 0, 0) }
        private val src = Rect()
        override fun draw(canvas: Canvas) {
            val b = bounds
            if (cover) {
                val scale = maxOf(b.width().toFloat() / bmp.width, b.height().toFloat() / bmp.height)
                val sw = (b.width() / scale).toInt(); val sh = (b.height() / scale).toInt()
                val sx = (bmp.width - sw) / 2; val sy = (bmp.height - sh) / 2
                src.set(sx, sy, sx + sw, sy + sh)
                canvas.drawBitmap(bmp, src, b, paint)
                canvas.drawRect(b, dimPaint)
            } else {
                src.set(0, 0, bmp.width, bmp.height)
                canvas.drawBitmap(bmp, src, b, paint)
            }
        }
        override fun setAlpha(alpha: Int) { paint.alpha = alpha }
        override fun setColorFilter(cf: ColorFilter?) { paint.colorFilter = cf }
        @Deprecated("Deprecated in Java")
        override fun getOpacity() = PixelFormat.OPAQUE
    }
}

fun Context.dp(v: Int) = (v * resources.displayMetrics.density + 0.5f).toInt()
