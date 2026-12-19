package org.versecomparer.core

import java.io.ByteArrayOutputStream
import java.io.DataOutputStream
import java.nio.ByteBuffer
import java.util.Date

/** The subset of Apple's binary property list format used by Verse Comparer study files. */
internal object BinaryPlist {
    private const val EPOCH = 978307200000L
    private const val MAX_OBJECTS = 500000
    private const val MAGIC = "bplist00"

    fun write(root: Map<String, Any>): ByteArray {
        val bytes = ByteArrayOutputStream()
        val out = DataOutputStream(bytes)
        out.writeBytes(MAGIC)
        val offsets = mutableListOf<Int>()
        fun header(tag: Int, length: Int) {
            if (length < 15) out.writeByte(tag + length)
            else { out.writeByte(tag + 15); out.writeByte(0x12); out.writeInt(length) }
        }
        fun encode(obj: Any?): Int {
            val children = when (obj) {
                is List<*> -> obj.map(::encode)
                is Map<*, *> -> obj.keys.map(::encode) + obj.values.map(::encode)
                else -> emptyList()
            }
            val index = offsets.size
            require(index < MAX_OBJECTS)
            offsets.add(bytes.size())
            when (obj) {
                is Boolean -> out.writeByte(if (obj) 9 else 8)
                is Int, is Long -> { out.writeByte(0x13); out.writeLong((obj as Number).toLong()) }
                is Double -> { out.writeByte(0x23); out.writeDouble(obj) }
                is Date -> { out.writeByte(0x33); out.writeDouble((obj.time - EPOCH) / 1000.0) }
                is ByteArray -> { header(0x40, obj.size); out.write(obj) }
                is String -> if (obj.all { it.code < 128 }) {
                    header(0x50, obj.length); out.writeBytes(obj)
                } else {
                    header(0x60, obj.length); out.writeChars(obj)
                }
                is List<*> -> header(0xa0, obj.size)
                is Map<*, *> -> header(0xd0, obj.size)
                else -> throw AppFailure("Unsupported study property.")
            }
            children.forEach(out::writeInt)
            return index
        }
        val top = encode(root)
        val table = bytes.size()
        offsets.forEach(out::writeInt)
        out.writeLong(0x0404)
        out.writeLong(offsets.size.toLong())
        out.writeLong(top.toLong())
        out.writeLong(table.toLong())
        return bytes.toByteArray()
    }

    fun read(bytes: ByteArray): Map<String, Any> {
        val trailer = bytes.size - 32
        require(trailer >= 8 && bytes.decodeToString(0, 8) == MAGIC)
        val buf = ByteBuffer.wrap(bytes)
        fun number(pos: Int, size: Int): Int {
            require(size in 1..8 && pos in 0..bytes.size - size)
            var n = 0L
            repeat(size) {
                n = n * 256 + (bytes[pos + it].toInt() and 255)
                require(n <= Int.MAX_VALUE)
            }
            return n.toInt()
        }
        val offsetBytes = number(trailer + 6, 1)
        val refBytes = number(trailer + 7, 1)
        val count = number(trailer + 8, 8)
        val top = number(trailer + 16, 8)
        val table = number(trailer + 24, 8)
        require(count in 1..MAX_OBJECTS && offsetBytes in 1..8 && refBytes in 1..8 && table in 8..trailer - count * offsetBytes)
        // Bound expanded references too. Sharing and cycles must not amplify small untrusted inputs.
        var remaining = MAX_OBJECTS
        var payload = bytes.size.toLong() + 8_000_000
        fun decode(index: Int, depth: Int): Any {
            require(index in 0 until count && depth < 24 && --remaining >= 0)
            var pos = number(table + index * offsetBytes, offsetBytes)
            require(pos in 8 until table)
            val marker = number(pos++, 1)
            val tag = marker ushr 4
            var n = marker and 15
            if (tag >= 4 && n == 15) {
                val m = number(pos++, 1)
                require(m in 0x10..0x13)
                val size = 1 shl (m and 15)
                n = number(pos, size)
                pos += size
            }
            fun child(i: Int) = decode(number(pos + i * refBytes, refBytes), depth + 1)
            return when (tag) {
                0 -> { require(n in 8..9); n == 9 }
                1 -> { require(n in 0..3); number(pos, 1 shl n) }
                2 -> { require(n in 2..3); if (n == 2) buf.getFloat(pos).toDouble() else buf.getDouble(pos) }
                3 -> Date(EPOCH + (buf.getDouble(pos) * 1000).toLong())
                4, 5, 6 -> {
                    val unit = if (tag == 6) 2 else 1
                    require(n <= (table - pos) / unit)
                    payload -= n * unit
                    require(payload >= 0)
                    if (tag == 4) bytes.copyOfRange(pos, pos + n)
                    else String(bytes, pos, n * unit, if (tag == 5) Charsets.US_ASCII else Charsets.UTF_16BE)
                }
                10 -> {
                    require(n <= remaining && n <= (table - pos) / refBytes)
                    List(n) { child(it) }
                }
                13 -> {
                    require(n <= remaining / 2 && n <= (table - pos) / (2 * refBytes))
                    buildMap { repeat(n) { put(child(it) as String, child(it + n)) } }
                }
                else -> throw AppFailure("Unsupported study property.")
            }
        }
        @Suppress("UNCHECKED_CAST")
        return decode(top, 0) as Map<String, Any>
    }
}
