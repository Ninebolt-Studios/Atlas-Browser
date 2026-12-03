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
    val wallpapers = listOf("aurora", "dusk", "ember", "ocean", "forest", "black")

    private class Blob(val x: Float, val y: Float, val rx: Float, val ry: Float, val color: Int)
    private class Set(val bg: Int, val blobs: List<Blob>)

    private fun c(hex: String) = Color.parseColor(hex)
    private fun b(x: Double, y: Double, rx: Double, ry: Double, col: String) = Blob(x.toFloat(), y.toFloat(), rx.toFloat(), ry.toFloat(), c(col))

    // Same sets as every other Atlas.
    private val sets = mapOf(
        "aurora" to Set(c("#DFE7EE"), listOf(b(.78, .08, .34, .26, "#FFFBE8"), b(.10, .22, .42, .32, "#A7CBE8"), b(.92, .55, .36, .30, "#86B38A"), b(.08, .75, .40, .30, "#6F9F78"), b(.60, 1.0, .50, .30, "#C9B49A"))),
        "dusk" to Set(c("#D9D2EA"), listOf(b(.78, .14, .38, .28, "#FFD6A5"), b(.18, .30, .45, .35, "#B8A9E0"), b(.85, .70, .40, .32, "#E6A8C8"), b(.25, 1.0, .55, .35, "#7D6BB3"))),
        "ember" to Set(c("#EFD9C3"), listOf(b(.80, .12, .40, .30, "#FFF1C9"), b(.15, .35, .45, .35, "#F2B880"), b(.88, .72, .40, .32, "#E08E6D"), b(.30, 1.0, .55, .35, "#B5714F"))),
        "ocean" to Set(c("#CFE2F1"), listOf(b(.75, .10, .40, .30, "#FFFFFF"), b(.15, .25, .45, .35, "#8FC3EA"), b(.90, .65, .40, .32, "#5F9FD6"), b(.30, 1.0, .55, .35, "#3F7FB8"))),
        "forest" to Set(c("#D7E6D3"), listOf(b(.78, .10, .40, .30, "#FFFBE6"), b(.12, .40, .42, .34, "#7FB07A"), b(.90, .62, .38, .30, "#5E9A6B"), b(.35, 1.0, .55, .38, "#3F7A4F"))),
        "black" to Set(c("#1F2227"), listOf(b(.20, .15, .40, .30, "#6B7280"), b(.85, .60, .35, .28, "#4B5563"), b(.30, .95, .50, .35, "#374151")))
    )

    fun isDark(wp: String) = wp == "black" || wp == "photo"
    fun base(wp: String) = (sets[wp] ?: sets.getValue("aurora")).bg

    // Text and panel colors for the current wallpaper.
    fun fg(wp: String) = if (isDark(wp)) Color.WHITE else c("#1D1F23")
    fun dim(wp: String) = if (isDark(wp)) Color.argb(204, 255, 255, 255) else c("#5D636B")
    fun frost(wp: String) = if (isDark(wp)) Color.argb(46, 255, 255, 255) else Color.argb(64, 255, 255, 255)
    fun frost2(wp: String) = if (isDark(wp)) Color.argb(66, 255, 255, 255) else Color.argb(115, 255, 255, 255)
    fun rim(wp: String) = if (isDark(wp)) Color.argb(64, 255, 255, 255) else Color.argb(217, 255, 255, 255)
    val accent = Color.parseColor("#2F6BFF")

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
        val set = sets[wp] ?: sets.getValue("aurora")
        val bw = maxOf(64, w / 4); val bh = maxOf(64, h / 4)
        val bmp = Bitmap.createBitmap(bw, bh, Bitmap.Config.ARGB_8888)
        paint(Canvas(bmp), set, bw.toFloat(), bh.toFloat())
        return Stretch(bmp, false)
    }

    /** A small preview tile of a wallpaper. */
    private val swatches = HashMap<String, Bitmap>()
    fun swatch(wp: String, size: Int): Bitmap = swatches.getOrPut("$wp/$size") {
        val set = sets[wp] ?: sets.getValue("aurora")
        val bmp = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        paint(Canvas(bmp), set, size.toFloat(), size.toFloat())
        bmp
    }

    private fun paint(cv: Canvas, set: Set, w: Float, h: Float) {
        cv.drawColor(set.bg)
        val p = Paint(Paint.ANTI_ALIAS_FLAG)
        for (bl in set.blobs) {
            val cx = bl.x * w; val cy = bl.y * h; val r = bl.rx * w
            val col = bl.color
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
