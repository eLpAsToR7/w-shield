package digital.worldkonnekt.wshield.filter

import java.io.File
import java.util.concurrent.atomic.AtomicReference

/**
 * DÃ©cide si un domaine doit Ãªtre bloquÃ©.
 *
 * - `blocked`   : set de domaines issus des listes compilÃ©es (Flutter Ã©crit
 *                 `compiled_hosts.txt`, une entrÃ©e par ligne).
 * - `userAllow` : domaines toujours autorisÃ©s (prioritÃ© maximale).
 * - `userBlock` : domaines toujours bloquÃ©s.
 *
 * Le match couvre le domaine exact et tous ses sous-domaines
 * (`ads.example.com` est bloquÃ© si `example.com` est dans la liste).
 */
class BlocklistEngine {

    private data class Snapshot(
        val blocked: Set<String>,
        val userAllow: Set<String>,
        val userBlock: Set<String>,
    )

    private val ref = AtomicReference(Snapshot(emptySet(), emptySet(), emptySet()))

    val size: Int get() = ref.get().blocked.size

    fun loadFromFile(path: String?) {
        if (path == null) return
        val f = File(path)
        if (!f.exists()) return
        val set = HashSet<String>(300_000)
        f.forEachLine { line ->
            val d = line.trim().lowercase()
            if (d.isNotEmpty() && !d.startsWith("#")) set.add(d)
        }
        ref.updateAndGet { it.copy(blocked = set) }
    }

    fun setUserRules(allow: Collection<String>, block: Collection<String>) {
        ref.updateAndGet {
            it.copy(
                userAllow = allow.map { d -> d.trim().lowercase() }.toHashSet(),
                userBlock = block.map { d -> d.trim().lowercase() }.toHashSet(),
            )
        }
    }

    fun isBlocked(host: String): Boolean {
        val name = host.trim('.').lowercase()
        if (name.isEmpty()) return false
        val snap = ref.get()

        if (matches(name, snap.userAllow)) return false
        if (matches(name, snap.userBlock)) return true
        return matches(name, snap.blocked)
    }

    /** true si `name` == une entrÃ©e, ou en est un sous-domaine. */
    private fun matches(name: String, set: Set<String>): Boolean {
        if (set.isEmpty()) return false
        if (name in set) return true
        var idx = name.indexOf('.')
        while (idx != -1) {
            if (name.substring(idx + 1) in set) return true
            idx = name.indexOf('.', idx + 1)
        }
        return false
    }
}
