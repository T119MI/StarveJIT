/* Build 765779 FindEntities distance order, shared by the Linux and
   Win64 unity builds. Input items are in spatial scan order. Distances
   have already passed the nonnegative squared-radius comparison. */
#ifndef SJ_DST_FIND_ORDER_H
#define SJ_DST_FIND_ORDER_H

#ifdef _WIN32
typedef SjSrvFindEntItem SjFindEntItem;
#define SJ_FE_INSERTION_MAX 32u
#else
#define SJ_FE_INSERTION_MAX 16u
#endif

_Static_assert(sizeof(SjFindEntItem) == 8 && offsetof(SjFindEntItem, dist2) == 0,
               "FindEntities SIMD distance layout");

static void sj_find_ent_insertion_sort(SjFindEntItem *a, size_t n)
{
  size_t i;
  for (i = 1u; i < n; i++) {
    SjFindEntItem key = a[i];
    size_t j = i;
    while (j > 0 && key.dist2 < a[j - 1u].dist2) {
      a[j] = a[j - 1u];
      j--;
    }
    a[j] = key;
  }
}

static void sj_find_ent_heap_adjust(SjFindEntItem *a, size_t top, size_t n,
                                     SjFindEntItem key)
{
  size_t hole = top;
  while (hole < n/2) {
    size_t child = 2*hole + 1;
    if (child+1 < n && a[child+1].dist2 >= a[child].dist2) child++;
    a[hole] = a[child];
    hole = child;
  }
  while (hole > top && a[(hole-1)/2].dist2 < key.dist2) {
    a[hole] = a[(hole-1)/2];
    hole = (hole-1)/2;
  }
  a[hole] = key;
}

static void sj_find_ent_heap_sort(SjFindEntItem *a, size_t n)
{
  for (size_t i = n/2; i; i--)
    sj_find_ent_heap_adjust(a, i-1, n, a[i-1]);
  while (--n) {
    SjFindEntItem tmp = a[n];
    a[n] = a[0];
    sj_find_ent_heap_adjust(a, 0, n, tmp);
  }
}

/* Four adjacent distance keys in scan order or in reverse order. */
static inline __m128 sj_fe_forward4(const SjFindEntItem *v)
{
  __m128 a = _mm_loadu_ps((const float *)v);
  __m128 b = _mm_loadu_ps((const float *)(v+2));
  return _mm_shuffle_ps(a, b, 0x88);
}

#ifdef _WIN32
static inline void sj_fe_swap(SjFindEntItem *a, SjFindEntItem *b)
{
  SjFindEntItem tmp = *a;
  *a = *b;
  *b = tmp;
}

static inline void sj_fe_median(SjFindEntItem *a, SjFindEntItem *b, SjFindEntItem *c)
{
  if (a->dist2 > b->dist2) sj_fe_swap(a, b);
  if (b->dist2 > c->dist2) {
    sj_fe_swap(b, c);
    if (a->dist2 > b->dist2) sj_fe_swap(a, b);
  }
}

/* Win64 server 0x1140e0 and client 0x121050 group equal distances at
   the pivot. Above 41 elements the pivot comes from three medians. */
static void sj_fe_win_sort(SjFindEntItem *a, size_t n, size_t budget)
{
  while (n > SJ_FE_INSERTION_MAX) {
    size_t mid = n/2, lo = mid, hi = mid+1, i, j;
    float pivot;
    if (!budget) {
      sj_find_ent_heap_sort(a, n);
      return;
    }
    if (n > 41) {
      size_t s = n/8;
      sj_fe_median(a, a+s, a+2*s);
      sj_fe_median(a+mid-s, a+mid, a+mid+s);
      sj_fe_median(a+n-1-2*s, a+n-1-s, a+n-1);
      sj_fe_median(a+s, a+mid, a+n-1-s);
    } else {
      sj_fe_median(a, a+mid, a+n-1);
    }
    pivot = a[mid].dist2;
    while (lo && a[lo-1].dist2 == pivot) lo--;
    while (hi < n && a[hi].dist2 == pivot) hi++;
    i = lo;
    j = hi;
    for (;;) {
      while (j < n && a[j].dist2 >= pivot) {
        if (a[j].dist2 == pivot) sj_fe_swap(a+hi++, a+j);
        j++;
      }
      while (i && a[i-1].dist2 <= pivot) {
        i--;
        if (a[i].dist2 == pivot) sj_fe_swap(a+(--lo), a+i);
      }
      /* Rotate the equal range by one if just one scan is exhausted. */
      if (!i) {
        if (j == n) break;
        if (hi != j) sj_fe_swap(a+lo, a+hi);
        sj_fe_swap(a+lo++, a+j++);
        hi++;
      } else if (j == n) {
        sj_fe_swap(a+(--i), a+(--lo));
        sj_fe_swap(a+lo, a+(--hi));
      } else {
        sj_fe_swap(a+(--i), a+j++);
      }
    }
    budget = budget/2 + budget/4;
    if (lo < n-hi) {
      sj_fe_win_sort(a, lo, budget);
      a += hi;
      n -= hi;
    } else {
      sj_fe_win_sort(a+hi, n-hi, budget);
      n = lo;
    }
  }
  sj_find_ent_insertion_sort(a, n);
}

static inline void sj_find_ent_stock_sort(SjFindEntItem *a, size_t n)
{
  sj_fe_win_sort(a, n, n);
}
#else
/* Linux 0x1bd900 swaps the median into slot zero and partitions above
   16 items. Equal keys are swapped from opposite ends of each partition. */
static inline __m128 sj_fe_reverse4(const SjFindEntItem *v)
{
  __m128 a = _mm_loadu_ps((const float *)(v-2));
  __m128 b = _mm_loadu_ps((const float *)(v-4));
  return _mm_shuffle_ps(a, b, 0x22);
}

static void sj_find_ent_qsort_rec(SjFindEntItem *a, size_t n, int depth)
{
  while (n > SJ_FE_INSERTION_MAX) {
    size_t mid = n/2, i = 1, j = n, m;
    float x = a[1].dist2, y = a[mid].dist2, z = a[n-1].dist2, pivot;
    SjFindEntItem tmp;
    if (depth-- == 0) {
      sj_find_ent_heap_sort(a, n);
      return;
    }
    m = x < y ? (y < z ? mid : x < z ? n-1 : 1)
              : (x < z ? 1 : y < z ? n-1 : mid);
    tmp = a[0]; a[0] = a[m]; a[m] = tmp;
    pivot = a[0].dist2;
    /* Batch the two partition scans without changing a single swap.
       The masks enumerate the next out-of-place items from either end.
       Stop before the blocks overlap and finish the crossing as usual. */
    if (n >= 48) {
      __m128 p = _mm_set1_ps(pivot);
      while (i+16 <= j) {
        unsigned left = _mm_movemask_ps(_mm_cmpge_ps(sj_fe_forward4(a+i), p)) |
                       (_mm_movemask_ps(_mm_cmpge_ps(sj_fe_forward4(a+i+4), p)) << 4);
        unsigned right = _mm_movemask_ps(_mm_cmple_ps(sj_fe_reverse4(a+j), p)) |
                        (_mm_movemask_ps(_mm_cmple_ps(sj_fe_reverse4(a+j-4), p)) << 4);
        while (left && right) {
          size_t l = i+__builtin_ctz(left), r = j-1-__builtin_ctz(right);
          tmp = a[l]; a[l] = a[r]; a[r] = tmp;
          left &= left-1;
          right &= right-1;
        }
        i += __builtin_ctz(left | 256u);
        j -= __builtin_ctz(right | 256u);
      }
    }
    for (;;) {
      while (a[i].dist2 < pivot) i++;
      do { j--; } while (pivot < a[j].dist2);
      if (i >= j) break;
      tmp = a[i]; a[i++] = a[j]; a[j] = tmp;
    }
    sj_find_ent_qsort_rec(a+i, n-i, depth);
    n = i;
  }
  sj_find_ent_insertion_sort(a, n);
}

static inline void sj_find_ent_stock_sort(SjFindEntItem *a, size_t n)
{
  sj_find_ent_qsort_rec(a, n, 2*(63 - __builtin_clzll(n)));
}

/* When every distance ties, the pivot is always the middle item. Each
   partition swaps the halves, leaving the first item of each half in
   front of its reversed tail. Emit that permutation in one linear pass. */
static void sj_fe_equal_order(SjFindEntItem *dst, size_t n, SjFindEntItem first,
                              const SjFindEntItem *tail, ptrdiff_t stride)
{
  while (n > SJ_FE_INSERTION_MAX) {
    ptrdiff_t mid = (ptrdiff_t)n/2;
    sj_fe_equal_order(dst, n-mid, tail[(mid-1)*stride],
                      tail+((ptrdiff_t)n-2)*stride, -stride);
    dst += n-mid;
    n = mid;
    tail += (mid-2)*stride;
    stride = -stride;
  }
  dst[0] = first;
  for (ptrdiff_t i = 1; i < (ptrdiff_t)n; i++) dst[i] = tail[(i-1)*stride];
}

#endif

/* Opt 73B. Stable radix order is sufficient only when no two distances
   compare equal. Never modify scan order until we have proved that. */
#define SJ_FE_SORT_CAP 2048u
typedef struct SjFindSortScratch {
  SjFindEntItem a[SJ_FE_SORT_CAP], b[SJ_FE_SORT_CAP];
  size_t cached;
} SjFindSortScratch;

static inline uint32_t sj_fe_key(float d)
{
  uint32_t key;
  memcpy(&key, &d, sizeof(key));
  return key & 0x7fffffffU;  /* Squared distances, including both zeros. */
}

/* In-place exclusive prefix sum over four buckets per iteration. */
static inline void sj_fe_offsets(uint32_t *count)
{
  __m128i base = _mm_setzero_si128();
  for (unsigned i = 0; i < 256; i += 4) {
    __m128i v = _mm_loadu_si128((const __m128i *)(count+i));
    v = _mm_add_epi32(v, _mm_slli_si128(v, 4));
    v = _mm_add_epi32(v, _mm_slli_si128(v, 8));
    _mm_storeu_si128((__m128i *)(count+i), _mm_add_epi32(base, _mm_slli_si128(v, 4)));
    base = _mm_add_epi32(base, _mm_shuffle_epi32(v, 0xff));
  }
}

static inline int sj_fe_strict_order(const SjFindEntItem *v, size_t n)
{
  size_t i = 1;
  for (; i+3 < n; i += 4) {
    if (_mm_movemask_ps(_mm_cmpge_ps(sj_fe_forward4(v+i-1), sj_fe_forward4(v+i)))) return 0;
  }
  for (; i < n; i++) if (v[i-1].dist2 >= v[i].dist2) return 0;
  return 1;
}

static inline int sj_fe_all_equal(const SjFindEntItem *v, size_t n)
{
  __m128 x = _mm_set1_ps(v->dist2);
  size_t i = 1;
  for (; i+3 < n; i += 4)
    if (_mm_movemask_ps(_mm_cmpneq_ps(sj_fe_forward4(v+i), x))) return 0;
  for (; i < n; i++) if (v[i].dist2 != v[0].dist2) return 0;
  return 1;
}

static SjFindEntItem *sj_fe_radix_passes(SjFindEntItem *items, size_t n,
                                           SjFindEntItem *a, SjFindEntItem *b)
{
  SjFindEntItem *src = items;
  uint32_t cnt[4][256], diff = 0, first = sj_fe_key(items[0].dist2);
  size_t i;
  memset(cnt, 0, sizeof(cnt));
  for (i = 0; i < n; i++) {
    uint32_t k = sj_fe_key(items[i].dist2);
    diff |= k ^ first;
    cnt[0][k & 255]++;
    cnt[1][(k>>8) & 255]++;
    cnt[2][(k>>16) & 255]++;
    cnt[3][k>>24]++;
  }
  for (unsigned p = 0; p < 4; p++) {
    unsigned shift = p*8;
    uint32_t *c = cnt[p];
    SjFindEntItem *dst = src == a ? b : a;
    if (((diff >> shift) & 255) == 0) continue;
    sj_fe_offsets(c);
    for (i = 0; i < n; i++) {
      uint32_t k = sj_fe_key(src[i].dist2);
      dst[c[(k>>shift)&255]++] = src[i];
    }
    src = dst;
  }
  return src;
}

/* If the last permutation orders the current scan with exactly the
   same ties, all pairwise comparisons still hold, even for a moving
   origin. Only ranks are reused. No game pointers or GUIDs are cached. */
static int sj_fe_reuse_order(SjFindEntItem *items, size_t n,
                             const SjFindEntItem *rank, SjFindEntItem *out)
{
  size_t i;
  for (i = 0; i < n; i++) {
    out[i] = items[rank[i].guid];
    if (out[i].dist2 != rank[i].dist2) break;
  }
  if (!i) i = 1;
  for (; i < n; i++) {
    out[i] = items[rank[i].guid];
    if (out[i-1].dist2 > out[i].dist2 ||
        (out[i-1].dist2 == out[i].dist2) != (rank[i-1].dist2 == rank[i].dist2))
      return 0;
  }
  memcpy(items, out, n*sizeof(*out));
  return 1;
}

/* An early duplicate makes the radix pass unnecessary. A miss still
   needs the complete adjacent-key check after sorting. */
static inline int sj_fe_use_partition(const SjFindEntItem *items, size_t n)
{
  uint32_t sample[64] = {0};
  if (n < 48 || items[n/2].dist2 == items[n/2-1].dist2) return 1;
  for (size_t i = 0; i < 32; i++) {
    uint32_t k = sj_fe_key(items[i].dist2) + 1;
    unsigned slot = (k * 0x9e3779b9u) >> 26;
    if (sample[slot] == k) return 1;
    sample[slot] = k;
  }
  return 0;
}

static void sj_fe_order(SjFindEntItem *items, size_t n)
{
  static _Thread_local SjFindSortScratch scratch;
  SjFindEntItem *a = scratch.a, *b = scratch.b, *src;
  if (!items || n <= 1) return;
  if (n <= SJ_FE_INSERTION_MAX) {
    sj_find_ent_insertion_sort(items, n);
    return;
  }
  if (scratch.cached == n && sj_fe_reuse_order(items, n, a, b)) return;
  if (items[0].dist2 < items[1].dist2 && sj_fe_strict_order(items, n)) return;
  if (n > SJ_FE_SORT_CAP) {
    a = (SjFindEntItem *)malloc(2*n*sizeof(*items));
    if (!a) {
      sj_find_ent_stock_sort(items, n);
      return;
    }
    b = a+n;
  } else {
    scratch.cached = 0;
  }
  if (items[0].dist2 == items[1].dist2 && sj_fe_all_equal(items, n)) {
#ifdef _WIN32
    src = items;  /* The entire range is the pivot group. */
#else
    sj_fe_equal_order(a, n, items[0], items+1, 1);
    src = a;
#endif
  } else if (sj_fe_use_partition(items, n) ||
             !sj_fe_strict_order((src = sj_fe_radix_passes(items, n, a, b)), n)) {
    if (n > SJ_FE_SORT_CAP) {
      free(a);
      sj_find_ent_stock_sort(items, n);
      return;
    }
    for (size_t i = 0; i < n; i++) {
      a[i].dist2 = items[i].dist2;
      a[i].guid = (uint32_t)i;  /* Original scan index. */
    }
    sj_find_ent_stock_sort(a, n);
    for (size_t i = 0; i < n; i++) b[i] = items[a[i].guid];
    scratch.cached = n;
    src = b;
  }
  if (src != items) memcpy(items, src, n*sizeof(*src));
  if (n > SJ_FE_SORT_CAP) free(a);
}

#endif
