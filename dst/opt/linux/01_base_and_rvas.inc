/*
** StarveJIT Linux x86-64 DST Dedicated Server C++ Engine Optimizations
** (PIE ELF64 — Build-neutral base includes, helpers & active build RVA slices)
*/

#define _GNU_SOURCE
#include <ctype.h>
#include <emmintrin.h>
#include <errno.h>
#include <fcntl.h>
#include <float.h>
#include <limits.h>
#include <linux/futex.h>
#include <math.h>
#include <pthread.h>
#include <sched.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>
#include <xmmintrin.h>

#include "../sj_dst_opt_linux.h"
#include "../../inject/sj_dst_guid.h"
#ifndef STARVEJIT_OPT_UNIT_TEST
#include "luajit.h"
#include "lauxlib.h"
#include "lj_tab.h"
#include "lj_gc.h"
#else
#include "luajit.h"
#include "lauxlib.h"
#include "lj_tab.h"
static inline const Node *sj_guid_hash(const GCtab *t, const TValue *key,
                                       uint64_t inv, uint32_t divisor)
{
  if (divisor == (t->hmask | 1u)) {
    uint32_t slot = sj_guid_remainder(key->u32.lo + key->u32.hi, inv, divisor);
    return &noderef(t->node)[slot];
  }
  return hashnum(t, key);
}
static inline cTValue *sj_lj_tab_getu32_fastmod(const GCtab *t, uint32_t k,
                                                uint64_t inv, uint32_t divisor)
{
  TValue key;
  const Node *n;
  if (!t) return NULL;
  if (inarray(t, k)) return arrayslot(t, k);
  key.n = (lua_Number)k;
  n = sj_guid_hash(t, &key, inv, divisor);
  do {
    if (tvisnum(&n->key) && n->key.n == key.n)
      return &n->val;
  } while ((n = nextnode(n)));
  return NULL;
}
static inline cTValue *sj_lj_tab_getu32_fast(const GCtab *t, uint32_t k)
{
  return sj_lj_tab_getu32_fastmod(t, k, 0, 0);
}
#endif

/* Canonical component-MT cache states shared with vm/src/lj_api.c (P0-3). */
#ifndef SJ_COMP_MT_SAFE
#define SJ_COMP_MT_SAFE   1u
#define SJ_COMP_MT_UNSAFE 2u
#define SJ_COMP_MT_PROP   3u
#endif

/* Exact normalized DST stock script path check (A-05). */
static int sj_source_is_stock_script(const char *src, const char *rel_path)
{
  const char *p = src;
  const char *q = rel_path;
  if (!p || !q)
    return 0;
  if (*p == '@' || *p == '=')
    p++;
  while (p[0] == '.' && (p[1] == '/' || p[1] == '\\'))
    p += 2;
  if (p[0] == '.' && p[1] == '.' && (p[2] == '/' || p[2] == '\\') &&
      p[3] == 'd' && p[4] == 'a' && p[5] == 't' && p[6] == 'a' &&
      (p[7] == '/' || p[7] == '\\')) {
    p += 8;
  } else if (p[0] == 'd' && p[1] == 'a' && p[2] == 't' && p[3] == 'a' &&
             (p[4] == '/' || p[4] == '\\')) {
    p += 5;
  }
  while (*p && *q) {
    char cp = (*p == '\\') ? '/' : *p;
    if (cp != *q)
      return 0;
    p++;
    q++;
  }
  return (*p == '\0' && *q == '\0') ? 1 : 0;
}

#if defined(STARVEJIT_OPT_UNIT_TEST) || defined(STARVEJIT_HAS_ENTITY_SKIP_PROBES)
static int sj_verify_fn_source(lua_State *L, int fn_idx, const char *rel_script,
                               const void **cached_ptr)
{
  const void *fn_ptr;
  if (!lua_isfunction(L, fn_idx))
    return 0;
  fn_ptr = lua_topointer(L, fn_idx);
  if (!*cached_ptr) {
    lua_Debug ar;
    memset(&ar, 0, sizeof(ar));
    lua_pushvalue(L, fn_idx);
    if (!lua_getinfo(L, ">S", &ar) ||
        !sj_source_is_stock_script(ar.source, rel_script))
      return 0;
    *cached_ptr = fn_ptr;
    return 1;
  }
  if (fn_ptr == *cached_ptr)
    return 1;
  return 0;
}
#endif

static inline void sj_ro_mt_epoch_bump(uint32_t *epoch, uint32_t *gen, size_t n)
{
  if (++(*epoch) == 0u) {
    if (gen && n > 0u)
      memset(gen, 0, n * sizeof(uint32_t));
    *epoch = 1u;
  }
}

#ifdef STARVEJIT_OPT_UNIT_TEST
#define SJ_OPT_API
#else
#define SJ_OPT_API static __attribute__((unused))
#endif

/* Build-invariant Klei component TypeID & tag SDBM/FNV hashes */
#define DST_COMP_TYPEID_TRANSFORM        0x36e2166cu
#define DST_COMP_TYPEID_ANIMSTATE        0x1f59da00u
#define DST_COMP_TYPEID_NETWORK          0x64d5c3eeu
#define DST_COMP_TYPEID_SOUND            0xeea70effu
#define DST_COMP_TYPEID_PHYSICS          0xea2ffc07u
#define DST_COMP_TYPEID_FOLLOWER         0x3f8e281eu
#define DST_COMP_TYPEID_MINIMAP          0xdf465b08u
#define DST_COMP_TYPEID_LIGHT            0xb7134338u
#define DST_COMP_TYPEID_DYNSHADOW        0x56462bdfu
#define DST_COMP_TYPEID_NET6C28          0xb66c4a9bu
#define DST_COMP_TYPEID_NET7148          0x8a4ef7a6u
#define DST_COMP_TYPEID_NET7BF8          0x7eebc81du
#define DST_COMP_TYPEID_UITRANSFORM      0xd74dae38u
#define DST_TAG_HASH_PLATFORM_WALK       0x383225a1u

/* Active DST build identities, typed ABI layouts, contracts & PIE RVAs */
#include "../../builds/active_meta.inc"
#include "../../builds/active_linux_rvas.inc"

/* Little-endian 32-bit RIP-relative displacement bytes for static byte signatures */
#define SJ_REL32_BYTES(tgt, next_ip) \
  (uint8_t)(((uint32_t)((uintptr_t)(tgt) - (uintptr_t)(next_ip))) & 0xffu), \
  (uint8_t)((((uint32_t)((uintptr_t)(tgt) - (uintptr_t)(next_ip))) >> 8) & 0xffu), \
  (uint8_t)((((uint32_t)((uintptr_t)(tgt) - (uintptr_t)(next_ip))) >> 16) & 0xffu), \
  (uint8_t)((((uint32_t)((uintptr_t)(tgt) - (uintptr_t)(next_ip))) >> 24) & 0xffu)
