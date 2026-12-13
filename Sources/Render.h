#pragma once

#include <CoreAudio/CoreAudio.h>
#include <math.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <string.h>

// One writer (the HAL callback) for current. Control-side fields are lock-free.
_Static_assert(__atomic_always_lock_free(sizeof(float), 0), "need lock-free gains");
typedef struct {
    _Atomic float target;
    float current;
    float step;
    _Atomic unsigned callbacks;
    _Atomic bool invalid;
    _Atomic bool audible;
    _Atomic bool reducing;
    float recovery;
    float release;
    unsigned inputIndex;
    unsigned inputCount;
    unsigned outputCount;
} RenderState;

static inline float limited(float x) {
    if (!isfinite(x)) return 0;
    return fminf(1, fmaxf(-1, x));
}

static inline bool channels(const AudioBufferList *list, unsigned start, unsigned count,
                            float **left, float **right, unsigned *stride, unsigned *frames) {
    if (!list || !count || count > 2 || start + count > list->mNumberBuffers) return false;
    const AudioBuffer *a = &list->mBuffers[start];
    if (!a->mData || !a->mDataByteSize || !a->mNumberChannels || a->mNumberChannels > 2)
        return false;
    *stride = a->mNumberChannels;
    *frames = a->mDataByteSize / (sizeof(float) * *stride);
    *left = a->mData;
    if (count == 2) {
        const AudioBuffer *b = a + 1;
        if (*stride != 1 || !b->mData || b->mNumberChannels != 1 ||
            b->mDataByteSize != a->mDataByteSize) return false;
        *right = b->mData;
    } else {
        *right = *left + (*stride - 1);
    }
    return *frames > 0;
}

static inline void render(RenderState *s, const AudioBufferList *in, AudioBufferList *out) {
    float *l, *r, *ol, *oright;
    unsigned si, so, n, m;
    atomic_fetch_add_explicit(&s->callbacks, 1, memory_order_relaxed);
    if (!channels(in, s->inputIndex, s->inputCount, &l, &r, &si, &n) ||
        !channels(out, 0, s->outputCount, &ol, &oright, &so, &m) || n != m) {
        atomic_store(&s->invalid, true);
        return;
    }
    float target = atomic_load_explicit(&s->target, memory_order_relaxed);
    float gain = s->current;
    // Inspect this HAL buffer before writing. One linked limiter for both channels
    // preserves the stereo image. A new loud peak reduces gain immediately,
    // and quieter material recovers over ~150 ms without adding a delay line.
    float peak = 0;
    for (unsigned i = 0; i < n; i++) {
        peak = fmaxf(peak, fmaxf(fabsf(l[i*si]), fabsf(r[i*si])));
    }
    const float maxGain = fmaxf(gain, target);
    const float ceiling = maxGain > 1 && peak > 0 ? fmaxf(1, 0.985f / peak) : maxGain;
    const float reduction = fmaxf(0, maxGain - ceiling);
    float recovery = fmaxf(s->recovery, reduction);
    if (reduction > .01f) atomic_store_explicit(&s->reducing, true, memory_order_relaxed);
    for (unsigned i = 0; i < n; i++) {
        gain += fminf(s->step, fmaxf(-s->step, target - gain));
        float a = l[i*si], b = r[i*si];
        recovery = fmaxf(reduction, recovery * s->release);
        float applied = fminf(gain, fmaxf(1, maxGain - recovery));
        if (ol == oright) {
            ol[i*so] = limited((a+b)*0.5f*applied);
        } else {
            ol[i*so] = limited(a*applied);
            oright[i*so] = limited(b*applied);
        }
    }
    s->current = gain;
    s->recovery = recovery < .00001f ? 0 : recovery;
    if (peak > 0.00001f) atomic_store_explicit(&s->audible, true, memory_order_relaxed);
}
