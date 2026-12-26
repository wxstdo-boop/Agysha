package com.wetcorp.agysha

/** Accept only the stable tag selected by GitHub and its exact APK/hash pair. */
internal object ReleaseFeed {
    const val REPO = "https://github.com/wxstdo-boop/Agysha"
    data class Package(val tag: String, val url: String, val sha: String)

    fun parse(location: String, xml: String, abi: String): Package? {
        val tag = location.substringAfterLast('/').replace("%2B", "+", ignoreCase = true)
        if (!tag.matches(Regex("""v\d+\.\d+\.\d+\+\d+"""))) return null
        val entry = xml.split("<entry>").drop(1).map { it.substringBefore("</entry>") }
            .firstOrNull { it.contains("/$tag</id>") } ?: return null
        val name = "Agysha-${tag.drop(1)}-app-$abi.apk"
        val table = entry.replace("&lt;", "<").replace("&gt;", ">")
        val digest = Regex("""<td>${Regex.escape(name)}</td>\s*<td>([a-f0-9]{64})</td>""")
            .find(table)?.groupValues?.get(1) ?: return null
        val path = "$tag/$name".replace("+", "%2B")
        return Package(tag, "$REPO/releases/download/$path", digest)
    }
}
