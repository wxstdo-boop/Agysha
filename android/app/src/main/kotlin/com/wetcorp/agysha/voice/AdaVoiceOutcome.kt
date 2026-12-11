package com.wetcorp.agysha.voice

/** Only definitively unsupported input or an invalid pack may switch away from installed Voice A. */
internal enum class AdaVoiceOutcome { DONE, UNSUPPORTED_TEXT, INVALID_PACK, UNAVAILABLE }
