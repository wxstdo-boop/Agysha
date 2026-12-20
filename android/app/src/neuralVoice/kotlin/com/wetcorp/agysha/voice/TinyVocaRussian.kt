/*
 * Translated/adapted from tiny-voca-ru 0.2.3 frontend/g2p.py, stress.py, and tokenize.py.
 * Apache-2.0; upstream attribution and ruaccent MIT notices are in this prototype directory.
 * General Russian text normalization is intentionally not claimed by this prototype.
 */
package com.wetcorp.agysha.voice

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import java.io.Closeable
import java.io.File
import java.nio.LongBuffer
import java.security.MessageDigest
import java.text.Normalizer
import java.util.Locale
import java.util.zip.GZIPInputStream
import kotlin.math.exp

internal class TinyVocaRussian private constructor(
    private val dictionary: Map<String,List<String>>,
    private val accent: OrtSession,
    private val env: OrtEnvironment,
) : Closeable {
    private val t = RussianPhoneTables
    private val vowels = "аеёиоуыэюя"
    private val word = Regex("[а-яё+]+(?:-[а-яё+]+)*", RegexOption.IGNORE_CASE)
    private val lexemes = Regex("[а-яё+]+(?:-[а-яё+]+)*|[,.;:?!\"'()—…]", RegexOption.IGNORE_CASE)
    private val accentIds = t.ACCENT_VOCAB.withIndex().associate { it.value to it.index.toLong() }
    private val symbols = t.SYMBOLS.withIndex().associate { it.value to it.index.toLong() }
    private val pause = setOf(",", ";", ":", "—")
    private val terminal = setOf(".", "!", "?")

    private val sentenceEnd = Regex(
        """(?:(?<=[.!?…])|(?<=[.!?…]["')\]»“]))\s+(?=["'(\[«„]?\+?[А-ЯЁ])"""
    )
    private val abbreviation = Regex(
        """^(?:(?i:тыс|млн|млрд|руб|коп|долл|ул|пр|пер|наб|пл|обл|кв|стр|рис|см|им|св|др|г|д|п|т|ч|р|в|с|н)|[А-ЯЁ])\.$"""
    )

    /** Preserve each phrase and let its punctuation inform the local voice. */
    @Synchronized
    fun plan(text:String):List<TinyVocaVoice.Utterance> {
        val normalized = AdaVoiceText.markSplitGreetings(AdaVoiceText.normalize(text))
        val sentences=mutableListOf<String>()
        var pending=""
        for(piece in sentenceEnd.split(normalized.trim())) {
            pending=if(pending.isEmpty()) piece else "$pending $piece"
            if(!abbreviation.matches(pending.substringAfterLast(' '))) {
                sentences.add(pending)
                pending=""
            }
        }
        if(pending.isNotEmpty()) sentences.add(pending)
        require(sentences.size in 1..6)
        return sentences.map { sentence ->
            val spoken = sentence.trimEnd()
            val terminated = if (spoken.trimEnd('"', '\'', '»', ')').lastOrNull() in ".!?…,;:".toList()) {
                spoken
            } else {
                "$spoken."
            }
            tokenize(terminated).copy(prosody = AdaVoiceProsody.forPhrase(spoken))
        }
    }

    /** Long replies are split by punctuation and, only if a sentence is still
     * too long for Piper's encoder, at word boundaries. Stress, ё and all
     * Russian G2P rules come from the same frontend as tiny-voca. */
    @Synchronized
    fun piperPlan(text:String):List<PiperVoice.Utterance> {
        val normalized = AdaVoiceText.markSplitGreetings(AdaVoiceText.normalize(text))
        val sentences=mutableListOf<String>()
        var pending=""
        for(piece in sentenceEnd.split(normalized.trim())) {
            pending=if(pending.isEmpty()) piece else "$pending $piece"
            if(!abbreviation.matches(pending.substringAfterLast(' '))) {
                sentences.add(pending)
                pending=""
            }
        }
        if(pending.isNotEmpty()) sentences.add(pending)
        val chunks=sentences.flatMap { splitLong(it.trim()) }
        require(chunks.size in 1..32)
        return chunks.map { sentence ->
            val spoken=sentence.trimEnd()
            val terminated=if(spoken.trimEnd('"', '\'', '»', ')').lastOrNull() in ".!?…,;:".toList()) {
                spoken
            } else {
                "$spoken."
            }
            val utterance=tokenize(terminated)
            PiperVoice.Utterance(piperTokens(utterance),AdaVoiceProsody.forPhrase(spoken))
        }
    }

    private fun splitLong(sentence:String,max:Int=160):List<String> {
        if(sentence.length<=max) return listOf(sentence)
        val out=mutableListOf<String>()
        var start=0
        while(start<sentence.length) {
            var end=minOf(sentence.length,start+max)
            if(end<sentence.length) {
                val cut=sentence.lastIndexOfAny(charArrayOf(' ', ',', ';', ':'),end)
                if(cut>start+max/2) end=cut+1
            }
            val piece=sentence.substring(start,end).trim()
            if(piece.isNotEmpty()) out.add(piece)
            start=end
            while(start<sentence.length && sentence[start].isWhitespace()) start++
        }
        return out
    }

    private fun piperTokens(utterance:TinyVocaVoice.Utterance):LongArray {
        val out=mutableListOf(1L) // ^
        fun add(symbol:String) {
            for(c in symbol) {
                val id=piperIds[c] ?: throw IllegalArgumentException("Unsupported Piper phoneme: $c")
                out.add(id)
            }
        }
        for(i in utterance.tokens.indices) {
            val id=utterance.tokens[i]
            if(id<=2L) continue
            val symbol=t.SYMBOLS.getOrNull(id.toInt()) ?: continue
            when {
                symbol=="<sp>" -> if(out.lastOrNull()!=3L) out.add(3L)
                symbol=="\"" -> continue
                symbol in t.PUNCTUATION -> add(symbol)
                else -> {
                    if(utterance.stress.getOrNull(i)==1L) add("ˈ")
                    add(symbol)
                }
            }
        }
        if(out.lastOrNull()==3L) out.removeAt(out.lastIndex)
        out.add(2L) // $
        require(out.size in 3..512 && out.first()==1L && out.last()==2L)
        return out.toLongArray()
    }

    // Accept only already-normalized Cyrillic prose, not numbers/Latin/URLs that would be
    // silently mispronounced. Caller can fall back to platform TTS until the full port lands.
    @Synchronized
    fun tokenize(text: String): TinyVocaVoice.Utterance {
        val normalized = Normalizer.normalize(text, Normalizer.Form.NFC)
            .lowercase(Locale.ROOT).replace('«', '"').replace('»', '"')
            .replace('„', '"').replace('“', '"').replace('”', '"').replace('’', '\'')
            .replace('–', '—').replace(Regex("\\.{3,}"), "…")
            .replace(Regex("([$vowels])[\\u0300\\u0301]"), "+$1")
        require(normalized.length in 1..1600 &&
            normalized.all { it in 'а'..'я' || it in "ё+-" || it.isWhitespace() || it.toString() in t.PUNCTUATION })
        require(!Regex("\\+(?![$vowels])").containsMatchIn(normalized))
        val stressed = accentuate(normalized)
        val pieces = mutableListOf<Any>()
        val pending = mutableListOf<String>()
        fun flush() {
            if (pending.isNotEmpty()) pieces.addAll(phones(pending))
            pending.clear()
        }
        for (m in lexemes.findAll(stressed)) {
            if (m.value in t.PUNCTUATION) { flush(); pieces.add(m.value) }
            else pending.add(m.value)
        }
        flush()
        val lastSpeech = pieces.indexOfLast { it is List<*> }
        require(lastSpeech != -1)
        val result = mutableListOf("<bos>")
        val levels = mutableListOf(0L)
        fun push(value:String, level:Long=0) { result.add(value); levels.add(level) }
        fun lastSig() = result.last { it != "\"" }
        fun pop(predicate: (String) -> Boolean) {
            while (result.size > 1 && predicate(result.last())) {
                result.removeAt(result.lastIndex)
                levels.removeAt(levels.lastIndex)
            }
        }
        var seen = false
        for ((i,piece) in pieces.withIndex()) {
            if (piece is String) {
                val following = i < lastSpeech
                val pred = lastSig()
                val token = when {
                    piece == "'" -> continue
                    piece in setOf("(", ")", "—") -> {
                        if (!seen || !following || pred in pause || pred in terminal) continue
                        ","
                    }
                    piece == "…" -> {
                        if (following) {
                            if (!seen || pred in pause || pred in terminal) continue
                            ","
                        } else {
                            if (pieces.drop(i+1).any { it == "!" || it == "?" }) continue
                            "."
                        }
                    }
                    piece in terminal && following -> {
                        if (!seen || pred in pause || pred in terminal) continue
                        ","
                    }
                    else -> piece
                }
                if (token in pause) {
                    if (!seen) continue
                    if (token in setOf(";", ":") && result.last() == ",") pop { it == "," }
                    if (lastSig() in pause || lastSig() in terminal) continue
                } else if (token in terminal) {
                    pop { it in pause }
                    if (lastSig() in terminal) continue
                }
                if (result.last() != token) push(token)
            } else {
                @Suppress("UNCHECKED_CAST")
                val segments = piece as List<Segment>
                if (result.last() in t.PHONE_SET) push("<sp>")
                segments.forEach { push(it.phone, if (it.stressed) 1 else 0) }
                seen = true
            }
        }
        push("<eos>")
        return TinyVocaVoice.Utterance(result.map { symbols.getValue(it) }.toLongArray(), levels.toLongArray())
    }

    private fun fold(text: String) = text.replace("+","").replace('ё','е')
    private fun known(part: String): String? {
        AdaVoiceText.stressForWord(part)?.let { return it }
        val rows = dictionary[fold(part)].orEmpty()
        if ('ё' in part) {
            val matching = rows.firstOrNull { it.replace("+","") == part }
            return matching ?: part
        }
        return rows.firstOrNull() ?: part.indices.filter { part[it] in vowels }.singleOrNull()
            ?.let { part.take(it) + "+" + part.drop(it) }
    }
    private fun predict(part: String): String? {
        if (part.length > 58 || part.none { it in vowels }) return null
        val ids = longArrayOf(2, *part.map { accentIds[it.toString()] ?: 1 }.toLongArray(), 3)
        val shape = longArrayOf(1, ids.size.toLong())
        OnnxTensor.createTensor(env, LongBuffer.wrap(ids), shape).use { input ->
            OnnxTensor.createTensor(env, LongBuffer.wrap(LongArray(ids.size){1}), shape).use { mask ->
                OnnxTensor.createTensor(env, LongBuffer.wrap(LongArray(ids.size)), shape).use { types ->
                    accent.run(mapOf("input_ids" to input,"attention_mask" to mask,"token_type_ids" to types)).use { out ->
                        val rows=(out.get("logits").get().value as Array<*>).single() as Array<*>
                        val i = part.indices.filter { part[it] in vowels }.maxByOrNull {
                            val row = rows[it+1] as FloatArray
                            1 / row.sumOf { n -> exp((n-row[1]).toDouble()) }
                        } ?: return null
                        return part.take(i) + "+" + part.drop(i)
                    }
                }
            }
        }
    }

    private fun isClitic(parts: List<String>, index:Int): Boolean =
        parts[index] in t.STRESS_CLITICS ||
            (index > 0 && parts[index] in t.STRESS_ENCLITICS) ||
            (index < parts.lastIndex && parts[index] in t.STRESS_PROCLITICS)

    private fun adjacentWord(
        text: String,
        words: List<MatchResult>,
        index: Int,
        direction: Int,
    ): String? {
        val current = words[index]
        val adjacent = words.getOrNull(index + direction) ?: return null
        val (left, right) = if (direction < 0) adjacent to current else current to adjacent
        val between = text.substring(left.range.last + 1, right.range.first)
        return adjacent.value.takeIf { between.isNotEmpty() && between.all(Char::isWhitespace) }
            ?.replace("+", "")
    }

    private fun accentuate(text: String): String {
        val matches = word.findAll(text).toList()
        val words = matches.mapIndexed { matchIndex, match ->
            val w = match.value
            val parts = w.split('-')
            val plain = parts.map { it.replace("+","") }
            val whole = if ('-' in w && '+' !in w) dictionary[fold(w)]?.firstOrNull() else null
            val read = when {
                '+' in w -> parts
                whole != null -> whole.split('-')
                else -> parts.mapIndexed { i,p ->
                    if (isClitic(plain,i)) p else {
                        val previous = if (parts.size == 1) adjacentWord(text, matches, matchIndex, -1) else null
                        val contextual = if (p == "здорово" && parts.size == 1) {
                            AdaVoiceText.stressZdorovo(
                                text.subSequence(0, match.range.first),
                                text.subSequence(match.range.last + 1, text.length),
                                previous,
                            )
                        } else if (parts.size == 1) {
                            AdaVoiceText.contextualStress(
                                p,
                                previous,
                                adjacentWord(text, matches, matchIndex, 1),
                            )
                        } else null
                        contextual ?: known(p) ?: predict(p) ?: p
                    }
                }
            }
            read.mapIndexed { i,p -> if (isClitic(plain,i)) p.replace("+","") else p.replace("+ё","ё") }
                .joinToString("-")
        }.toMutableList()
        for (i in 1 until words.size) {
            if (fold(words[i-1]) == "не" && fold(words[i]) in t.NE_STRESSED &&
                '+' !in (matches[i-1].value+matches[i].value) &&
                text.substring(matches[i-1].range.last+1,matches[i].range.first).let { it.isNotEmpty() && it.all(Char::isWhitespace) }
            ) {
                words[i-1] = "н+е"
                words[i] = words[i].replace("+","")
            }
        }
        return buildString {
            var end=0
            matches.forEachIndexed { i,m -> append(text.substring(end,m.range.first)); append(words[i]); end=m.range.last+1 }
            append(text.substring(end))
        }
    }

    private data class UnitWord(val text:String, val key:String, val hyphen:Boolean) {
        val stressed get() = '+' in text || 'ё' in key
    }
    private data class Segment(
        var phone:String, val letter:Char=' ', var context:String="", val stressed:Boolean=false,
        var full:Boolean=false, var last:Boolean=false, var initial:Boolean=false,
        var finalLetter:Boolean=false, var loan:Boolean=false, var unit:Int=0,
    )
    private val clusters = listOf(
        "ть?ся$" to "ца", "вств" to "ств", "стск" to "ск", "н[тд](?=ск|ц)" to "н",
        "нтг" to "нг", "ндш" to "нш", "стн" to "сн", "здн" to "зн", "стл" to "сл",
        "лнц" to "нц", "рдц" to "рц", "[тд]ств" to "цтв",
        "[тд]ск(?=(ий|ая|ое|ие|ого|ому|ом|ой|ую|их|им|ими|а|у|е)?$)" to "цк",
    ).map { (r,s) -> Regex(r) to s }
    private val stray = Regex("\\+(?![$vowels])")
    private val hardE = Regex("[бвгджзклмнпрстфхц]\\+?э")

    private fun stem(plain:String):String? {
        for (cut in plain.length downTo 1) {
            val key=plain.take(cut); val ending=plain.drop(cut)
            if (ending in t.NOUN_ENDINGS) t.NOUN_STEMS[key]?.let { return it+ending }
            if (ending in t.ADJECTIVE_ENDINGS) t.ADJECTIVE_STEMS[key]?.let { return it+ending }
        }
        return null
    }
    private fun respell(word:String):String {
        val plain=word.replace("+","")
        var spelled=t.WORDS[plain] ?: stem(plain) ?: plain
        for ((r,s) in clusters) spelled=r.replace(spelled,s)
        if ((spelled.endsWith("ого") || spelled.endsWith("его")) && plain !in t.KEEP_G)
            spelled=spelled.dropLast(2)+"во"
        if (spelled == plain) return word
        val marks=mutableSetOf<Int>(); var count=0; var mark=false
        for (c in word) {
            if (c=='+') mark=true
            else if (c in vowels) { if (mark) marks.add(count); count++; mark=false }
        }
        count=0
        return buildString { for (c in spelled) {
            if (c in vowels) { if (count in marks) append('+'); count++ }
            append(c)
        } }
    }

    private fun spell(word:String):List<Segment> {
        val letters=mutableListOf<Char>(); val marks=mutableSetOf<Int>()
        for (c in word) if (c=='+') marks.add(letters.size) else letters.add(c)
        if (marks.isEmpty()) letters.forEachIndexed { i,c -> if (c=='ё') marks.add(i) }
        val out=mutableListOf<Segment>()
        for ((i,c) in letters.withIndex()) {
            val prev=letters.getOrElse(i-1){' '}; val next=letters.getOrElse(i+1){' '}
            val consonant=t.CONSONANT_PHONES[c.toString()]
            if (consonant!=null) {
                val soft=if(next.toString() in t.SOFTENING) t.SOFT[consonant] else null
                out.add(Segment(soft ?: consonant,c))
            } else if (c in vowels) {
                var sound=t.VOWEL_PHONES.getValue(c.toString())
                val context=when {
                    prev.toString() in t.CONSONANT_PHONES -> {
                        if (prev.toString() in t.HUSHING) {
                            if (c=='и') sound="ɨ"
                            if(c=='э') "hard" else "hush"
                        } else if (out.last().phone in t.SOFT_PHONES) "soft" else "hard"
                    }
                    c.toString() in t.IOTATED || (prev in "ьъ" && c in "ио") -> {
                        out.add(Segment("j")); "soft"
                    }
                    else -> ""
                }
                out.add(Segment(sound,c,context,i in marks,c=='ё' && i !in marks))
            }
        }
        out.lastOrNull { it.phone in t.VOWEL_SET }?.last=true
        out.firstOrNull()?.initial=true
        out.lastOrNull()?.finalLetter=true
        return out
    }

    private fun phones(words:List<String>):List<List<Segment>> {
        val groups=mutableListOf<MutableList<UnitWord>>()
        var pending=mutableListOf<UnitWord>()
        for (w in words) for ((i,p) in w.split('-').withIndex()) {
            val text=stray.replace(p,""); val key=text.replace("+","")
            if(key.isEmpty()) continue
            val u=UnitWord(text,key,i>0)
            if (u.stressed) { pending.add(u); groups.add(pending); pending=mutableListOf() }
            else if (groups.isNotEmpty() && pending.isEmpty() &&
                (u.hyphen || u.key in t.ENCLITICS ||
                    (groups.last().last().stressed && groups.last().last().key in t.PROCLITICS)))
                groups.last().add(u)
            else pending.add(u)
        }
        if(pending.isNotEmpty()) { if(groups.isEmpty()) groups.add(pending) else groups.last().addAll(pending) }
        return groups.map { segments(it) }.filter { it.isNotEmpty() }
    }

    private fun segments(units:List<UnitWord>):List<Segment> {
        val all=mutableListOf<Segment>()
        for ((i,u) in units.withIndex()) {
            val text=respell(u.text); val current=spell(text)
            val loan=hardE.containsMatchIn(text)
            for(s in current) {
                s.unit=i; s.loan=loan
                s.full=s.full || (u.key in t.NONREDUCING && !u.hyphen && s.phone=="o")
            }
            val first=current.firstOrNull(); val prev=all.lastOrNull()
            if(first != null && first.phone in t.VOWEL_SET && prev != null &&
                prev.phone !in t.VOWEL_SET && prev.phone !in t.SOFT_PHONES) {
                first.context="hard"
                if(first.phone=="i") first.phone="ɨ"
            }
            all.addAll(current)
        }
        for(i in 0 until all.lastIndex) {
            val a=all[i];val b=all[i+1]
            if(a.phone in setOf("ɡ","ɡʲ") && b.phone in setOf("k","kʲ","tɕ") && a.unit==b.unit)
                a.phone=if(a.phone=="ɡ") "x" else "xʲ"
        }
        var voiced:Boolean?=false
        for(s in all.asReversed()) {
            if(s.phone !in t.OBSTRUENTS) { voiced=null; continue }
            s.phone=when(voiced) {
                false -> t.VOICELESS_PARTNER[s.phone] ?: s.phone
                true -> t.VOICED_PARTNER[s.phone] ?: s.phone
                null -> s.phone
            }
            if(s.letter!='в') voiced=s.phone !in t.VOICELESS
        }
        for(i in all.lastIndex-1 downTo 0) {
            val a=all[i]; val b=all[i+1]; val soft=t.SOFT[a.phone] ?: continue
            if(b.phone==soft || (a.unit==b.unit && (
                (a.phone=="n" && b.phone in setOf("tɕ","ɕ")) ||
                    (a.phone in setOf("s","z") && b.phone in setOf("tʲ","dʲ","nʲ") && !a.initial && !a.loan)
            ))) a.phone=soft
        }
        val out=mutableListOf<Segment>()
        for(s in all) {
            val prev=out.lastOrNull(); val p=prev?.phone; val phone=s.phone
            val sibilant=p in setOf("s","sʲ","ʂ")
            val sh=(p in setOf("s","sʲ")&&phone=="ʂ") || (p in setOf("z","zʲ")&&phone=="ʐ")
            if(prev==null || p in t.VOWEL_SET || phone in t.VOWEL_SET) out.add(s)
            else if(prev.unit==s.unit) {
                if(p==phone) continue
                if(sh || (sibilant && phone in setOf("tɕ","ɕ")) ||
                    (p in setOf("t","tʲ","d","dʲ") && phone in setOf("ts","tɕ")))
                    prev.phone=if(phone=="tɕ" && sibilant) "ɕ" else phone
                else out.add(s)
            } else {
                if(sh || (sibilant && phone=="ɕ")) prev.phone=phone
                else if(sibilant && phone=="tɕ") prev.phone="ɕ"
                out.add(s)
            }
        }
        val indices=out.indices.filter { out[it].phone in t.VOWEL_SET }
        val stressIndex=indices.firstOrNull { out[it].stressed } ?: return out
        for((k,i) in indices.withIndex()) {
            val s=out[i]
            if(s.stressed || s.full || s.phone in setOf("u","i","ɨ")) continue
            val post=i>stressIndex; val pre1=indices.getOrNull(k+1)==stressIndex
            val following=out.getOrNull(i+1)?.phone
            val next2=out.getOrNull(i+2)
            val beforeFinalJe=following=="j" && next2?.finalLetter==true && next2.letter=='е' && next2.unit==s.unit
            s.phone=when {
                s.phone=="e" && post && ((s.finalLetter && s.context=="hush") ||
                    (beforeFinalJe && s.context in setOf("soft","hush"))) -> "ə"
                s.context=="soft" -> if(s.phone=="a" && post && s.last && following !in t.SOFT_PHONES) "ə" else "i"
                s.phone=="e" -> if(s.context=="hush") "ɨ" else "e"
                pre1 || (!post && s.context=="") -> "ɐ"
                else -> "ə"
            }
        }
        return out
    }

    @Synchronized
    override fun close()=accent.close()

    companion object {
        // espeak-ng IPA symbols of the Sherpa/Piper ru_RU-irina medium model.
        private val piperIds:Map<Char,Long> = mapOf(
            ' ' to 3L, '!' to 4L, '(' to 6L, ')' to 7L, ',' to 8L, '-' to 9L,
            '.' to 10L, ':' to 11L, ';' to 12L, '?' to 13L,
            'a' to 14L, 'b' to 15L, 'd' to 17L, 'e' to 18L, 'f' to 19L,
            'i' to 21L, 'j' to 22L, 'k' to 23L, 'm' to 25L, 'n' to 26L,
            'o' to 27L, 'p' to 28L, 'r' to 30L, 's' to 31L, 't' to 32L,
            'u' to 33L, 'v' to 34L, 'x' to 36L, 'z' to 38L,
            'ɐ' to 50L, 'ɕ' to 55L, 'ə' to 59L, 'ɡ' to 66L, 'ɨ' to 73L,
            'ʂ' to 95L, 'ʐ' to 106L, 'ʲ' to 119L, 'ˈ' to 120L,
        )

        fun open(dict:File, stressModel:File):TinyVocaRussian {
            Pin.requireApproved(dict, Pin.DICT)
            Pin.requireApproved(stressModel, Pin.ACCENT)
            val t=RussianPhoneTables
            val lexicon=GZIPInputStream(dict.inputStream()).bufferedReader(Charsets.UTF_8).useLines { rows ->
                rows.filter(String::isNotEmpty).associate { line ->
                    val readings=line.split(" ")
                    val key=readings[0].replace("+","").replace('ё','е')
                    val preferred=t.PREFERRED[key]
                    key to if(preferred!=null && preferred in readings) listOf(preferred)+readings.filter { it!=preferred }
                    else if(preferred!=null && key in setOf("андреевич","алексеевна","константинович","романович",
                            "иванович","павлович","игоревич","дмитриевич","глебович")) listOf(preferred)
                    else readings
                }
            }
            val env=OrtEnvironment.getEnvironment()
            env.setTelemetry(false)
            OrtSession.SessionOptions().use { options ->
                options.setIntraOpNumThreads(1)
                options.setInterOpNumThreads(1)
                return TinyVocaRussian(lexicon,env.createSession(stressModel.absolutePath,options),env)
            }
        }
    }
}
