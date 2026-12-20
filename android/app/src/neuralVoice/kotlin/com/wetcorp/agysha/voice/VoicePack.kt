package com.wetcorp.agysha.voice

import java.io.File
import java.io.InputStream
import java.io.OutputStream
import java.net.URI
import javax.net.ssl.HttpsURLConnection
import java.util.concurrent.TimeUnit
import java.util.zip.ZipFile

/** Pinned-only pack downloader. Runs quietly when a call warms the voice, never on launch. */
internal class VoicePack(
    private val root: File,
    private val open: (URI) -> HttpsURLConnection = { it.toURL().openConnection() as HttpsURLConnection },
) {
    val weights get() = File(root,"model.onnx")
    val dictionary get() = File(root,"stress.txt.gz")
    val accent get() = File(root,"accent.onnx")
    private val marker get() = File(root,"installed-v1")
    val installed get() = marker.isFile && weights.isFile && dictionary.isFile && accent.isFile

    fun remove() {
        check(!root.exists() || root.deleteRecursively())
    }

    // A caller-owned executor serializes download, verification and loading. No call text,
    // microphone data, device IDs or API keys go into these paths, headers or query strings.
    fun install(cancelled: () -> Boolean) {
        if (installed) {
            val good=runCatching {
                Pin.requireApproved(weights, Pin.MODEL)
                Pin.requireApproved(dictionary, Pin.DICT)
                Pin.requireApproved(accent, Pin.ACCENT)
            }.isSuccess
            if (good) return
        }
        check(root.isDirectory || root.mkdirs())
        marker.delete()
        val tmpModel=File.createTempFile("weights-", ".part", root)
        val tmpWheel=File.createTempFile("frontend-", ".part", root)
        val tmpDict=File.createTempFile("dict-", ".part", root)
        val tmpAccent=File.createTempFile("accent-", ".part", root)
        val end=System.nanoTime()+TimeUnit.MINUTES.toNanos(5)
        fun checkBudget() {
            check(!cancelled() && System.nanoTime()-end < 0) { "Voice install cancelled or timed out" }
        }
        try {
            download(MODEL_URI,tmpModel,Pin.MODEL,::checkBudget)
            download(WHEEL_URI,tmpWheel,WHEEL_PIN,::checkBudget)
            ZipFile(tmpWheel).use { zip ->
                fun extract(filename:String, dst:File, pin:Pin.Blob) {
                    val entry=checkNotNull(zip.getEntry("tiny_voca_ru/frontend/data/$filename"))
                    check(!entry.isDirectory && entry.size==pin.size)
                    zip.getInputStream(entry).use { input ->
                        dst.outputStream().use { output -> copyExact(input,output,pin.size,::checkBudget) }
                    }
                    Pin.requireApproved(dst,pin)
                }
                extract("stress.txt.gz",tmpDict,Pin.DICT)
                extract("accent.onnx",tmpAccent,Pin.ACCENT)
            }
            checkBudget()
            // Nothing is marked installed until all three validated artifacts are in place.
            for((from,to) in listOf(tmpModel to weights,tmpDict to dictionary,tmpAccent to accent)) {
                if(to.exists()) check(to.delete())
                check(from.renameTo(to))
            }
            checkBudget()
            check(marker.createNewFile())
        } finally {
            listOf(tmpModel,tmpWheel,tmpDict,tmpAccent).forEach { it.delete() }
        }
    }

    private fun download(uri: URI, dst:File, pin:Pin.Blob,checkBudget:()->Unit) {
        var next=uri
        repeat(5) {
            checkBudget()
            check(next.scheme=="https" && next.userInfo==null && next.fragment==null &&
                (next.port==-1 || next.port==443) && next.host in APPROVED_HOSTS)
            val conn=open(next)
            try {
                conn.connectTimeout=15_000
                conn.readTimeout=15_000
                conn.instanceFollowRedirects=false
                conn.setRequestProperty("Accept-Encoding","identity")
                val status=conn.responseCode
                if(status in setOf(301,302,303,307,308)) {
                    next=next.resolve(checkNotNull(conn.getHeaderField("Location")))
                    return@repeat
                }
                check(status==200)
                val advertised=conn.getHeaderField("Content-Length")?.toLongOrNull()
                check(advertised==null || advertised==pin.size)
                conn.inputStream.use { input -> dst.outputStream().use { output ->
                    copyExact(input,output,pin.size,checkBudget)
                } }
                Pin.requireApproved(dst,pin)
                return
            } finally { conn.disconnect() }
        }
        error("Too many redirects for voice pack")
    }

    private fun copyExact(input:InputStream,output:OutputStream,size:Long,checkBudget:()->Unit) {
        val bytes=ByteArray(32*1024)
        var copied=0L
        while(true) {
            checkBudget()
            val n=input.read(bytes)
            if(n<0) break
            copied+=n
            check(copied<=size) { "Voice download larger than pinned file" }
            output.write(bytes,0,n)
        }
        check(copied==size)
    }

    private companion object {
        val MODEL_URI=URI("https://huggingface.co/egnch/tiny-voca-ru/resolve/406538817cc365e55b6571c12b81ca74e4cb878c/onnx/model.onnx")
        val WHEEL_URI=URI("https://files.pythonhosted.org/packages/75/61/614fef11ee99d5693d709f5f0044d388a786fea7b255390c6e1e3e5a8a0f/tiny_voca_ru-0.2.3-py3-none-any.whl")
        val WHEEL_PIN=Pin.Blob(2_141_980,"d4ccb9bee32ef77a90bcc87ccbb8ea1feb827349b48623545d496216163349c2")
        val APPROVED_HOSTS=setOf("huggingface.co","us.aws.cdn.hf.co","cas-bridge.xethub.hf.co","cdn-lfs.huggingface.co","files.pythonhosted.org")
    }
}
