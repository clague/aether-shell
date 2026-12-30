#pragma once

#include <bit>

#ifdef __unix__
#include <dlfcn.h>
#endif

#ifdef __GLIBC__
#include <malloc.h>
#endif

namespace util {

// Flush thread-local caches and return freed heap pages to the OS.
// quickshell links libjemalloc.so.2, so glibc malloc_trim(0) alone is a no-op there.
inline void purgeAllocator() {
#ifdef __unix__
    using MallctlFn = int (*)(const char*, void*, size_t*, void*, size_t);
    static const MallctlFn k_mallctl = []() -> MallctlFn {
        const void* const sym = dlsym(RTLD_DEFAULT, "mallctl");
        if (!sym)
            return nullptr;
        // NOLINTNEXTLINE(bugprone-bitwise-pointer-cast) POSIX dlsym returns a symbol address as void*
        return std::bit_cast<MallctlFn>(sym);
    }();

    if (k_mallctl) {
        // MALLCTL_ARENAS_ALL is 4096 in jemalloc.
        constexpr auto k_allArenasPurge = "arena.4096.purge";
        constexpr auto k_allArenasDecay = "arena.4096.decay";
        static_cast<void>(k_mallctl("thread.tcache.flush", nullptr, nullptr, nullptr, 0));
        static_cast<void>(k_mallctl(k_allArenasPurge, nullptr, nullptr, nullptr, 0));
        static_cast<void>(k_mallctl(k_allArenasDecay, nullptr, nullptr, nullptr, 0));
        return;
    }
#endif

#ifdef __GLIBC__
    static_cast<void>(malloc_trim(0));
#endif
}

} // namespace util
