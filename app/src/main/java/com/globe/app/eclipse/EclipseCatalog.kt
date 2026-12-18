package com.globe.app.eclipse

/**
 * Solar and lunar eclipses from 1900 to 2100, from NASA's catalogs
 * ("Eclipse Predictions by Fred Espenak (NASA's GSFC)"), bundled as
 * `assets/eclipses_v1.tsv` by `tools/generate_eclipse_catalog.py`.
 */
object EclipseCatalog {

    const val ASSET = "eclipses_v1.tsv"

    enum class Kind { SOLAR, LUNAR }

    enum class Type { TOTAL, ANNULAR, HYBRID, PARTIAL, PENUMBRAL }

    class Eclipse(
        val kind: Kind,
        val type: Type,
        /** Instant of greatest eclipse, UTC. */
        val greatestMs: Long,
        val saros: Int,
        val gamma: Double,
        /** Solar: eclipse magnitude. Lunar: umbral magnitude. */
        val magnitude: Double,
        /** Lunar penumbral magnitude; NaN for solar eclipses. */
        val penumbralMagnitude: Double,
        /** Solar: point of greatest eclipse. Lunar: where the Moon is overhead. */
        val lat: Double,
        val lon: Double,
        /** Solar: central duration at greatest eclipse. Lunar: totality. Null if none. */
        val durationS: Int?,
        /** Lunar umbral (partial-phase) duration. */
        val partialS: Int?,
        /** Lunar penumbral duration. */
        val penumbralS: Int?,
        /** Width of the path of totality or annularity. */
        val widthKm: Int?
    ) {
        val isCentral: Boolean get() = kind == Kind.SOLAR && type != Type.PARTIAL
    }

    fun parse(text: String): List<Eclipse> = text.lineSequence()
        .filter { it.isNotBlank() && !it.startsWith("#") && !it.startsWith("kind\t") }
        .map { line ->
            val c = line.split('\t')
            Eclipse(
                kind = if (c[0] == "S") Kind.SOLAR else Kind.LUNAR,
                type = when (c[3].first()) {
                    'T' -> Type.TOTAL
                    'A' -> Type.ANNULAR
                    'H' -> Type.HYBRID
                    'N' -> Type.PENUMBRAL
                    else -> Type.PARTIAL
                },
                greatestMs = c[1].toLong() * 1000L,
                saros = c[4].toInt(),
                gamma = c[5].toDouble(),
                magnitude = c[6].toDouble(),
                penumbralMagnitude = c[7].toDoubleOrNull() ?: Double.NaN,
                lat = c[8].toDouble(),
                lon = c[9].toDouble(),
                durationS = c[10].toIntOrNull(),
                partialS = c[11].toIntOrNull(),
                penumbralS = c[12].toIntOrNull(),
                widthKm = c[13].toIntOrNull()
            )
        }
        .toList()

    @Volatile private var cached: List<Eclipse>? = null

    /** Parses the bundled catalog once; pass `{ context.assets.open(ASSET) }`. */
    fun all(open: () -> java.io.InputStream): List<Eclipse> = cached ?: synchronized(this) {
        cached ?: parse(open().bufferedReader().use { it.readText() }).also { cached = it }
    }

    /** The eclipse in progress at [timeMs], or the next one after it. */
    fun nextIndex(eclipses: List<Eclipse>, timeMs: Long): Int {
        val i = eclipses.indexOfFirst { it.greatestMs + 3 * 3_600_000L >= timeMs }
        return if (i < 0) eclipses.lastIndex else i
    }
}
