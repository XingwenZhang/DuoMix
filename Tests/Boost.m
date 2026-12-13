#import "../Sources/Mixer.m"
#include <stdio.h>

// Compare a quiet tone before and after maximum gain, through the actual callback.
static double measure(float amplitude, int level) {
    enum { frames = 480 };
    float source[frames*2], result[frames*2];
    double original = 0, processed = 0;
    for (int i=0; i<frames; ++i)
        source[2*i] = source[2*i+1] = amplitude*sin(2*M_PI*i/48);
    AudioBufferList in = {1,{{2,sizeof source,source}}};
    AudioBufferList out = {1,{{2,sizeof result,result}}};
    float gain = effectiveVolume(level,NO)/100.f;
    RenderState s = {.inputCount=1,.outputCount=1,.step=1.f/576,.release=expf(-1.f/7200),.current=1,.target=gain};
    for(int k=0; k<50; k++) processAudio(0,NULL,&in,NULL,&out,NULL,&s);
    for(int i=0;i<frames*2;i++) {
        original += source[i]*source[i];
        processed += result[i]*result[i];
    }
    double db = 10*log10(processed/original);
    int clipped = 0;
    for (int i=0;i<frames*2;i++) if (fabsf(result[i]) >= 1.f) clipped++;
    printf("input peak %.2f, slider %d%%, measured %+.2f dB, clipped %d/%d\n", amplitude, level, db, clipped, frames*2);
    return clipped ? -100 : db;
}
int main(void) {
    const int top = 600;
    double quiet = measure(.05f, top);
    double loud = measure(.8f, top);
    return quiet>=12 && loud>0 ? 0 : 1;
}
