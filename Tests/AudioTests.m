// Single translation unit lets us exercise internal realtime and matching functions
// without creating taps, reading the microphone, or changing device settings.
#import "../Sources/Mixer.m"
#include <assert.h>
#include <stdio.h>

static void checkGain(void) {
    float source[] = {0.8f,-0.8f,0.2f,0.1f};
    float target[4] = {};
    AudioBufferList in = {1,{{2,sizeof source,source}}};
    AudioBufferList out = {1,{{2,sizeof target,target}}};
    RenderState s = {.inputCount=1,.outputCount=1,.step=0.01};
    for (int n=0; n<=600; n++) {
        s.current = s.target = n/100.f;
        render(&s,&in,&out);
        for (int i=0;i<4;i++) {
            float expected = source[i]*fminf(n/100.f,0.985f/0.8f);
            assert(fabsf(target[i]-expected)<1e-6f);
        }
    }
    assert(s.callbacks == 601 && s.audible && !s.invalid);
    assert(s.reducing);
    s.target = 0;
    s.current = 1;
    render(&s,&in,&out);
    assert(fabsf(s.current-0.98f)<1e-6f);
    for(int i=0;i<60;i++) render(&s,&in,&out);
    assert(target[0]==0 && target[1]==0 && target[2]==0 && target[3]==0);
    out.mBuffers[0].mDataByteSize = 8;
    render(&s,&in,&out);
    assert(s.invalid);
    assert(limited(NAN)==0 && limited(INFINITY)==0);
}
static void checkPeaks(void) {
    // A loud left channel must attenuate the right by the same ratio.
    float stereo[] = {.9f,.09f,-.85f,-.085f};
    float result[4] = {};
    AudioBufferList in = {1,{{2,sizeof stereo,stereo}}};
    AudioBufferList out = {1,{{2,sizeof result,result}}};
    RenderState s = {.target=6,.current=6,.release=expf(-1.f/7200),
                     .inputCount=1,.outputCount=1};
    render(&s,&in,&out);
    assert(s.reducing && result[0] < 1 && result[0] > .97f);
    assert(fabsf(result[1]/result[0]-.1f)<1e-6f);
    stereo[0]=stereo[2]=.08f;
    render(&s,&in,&out);
    assert(result[0]<.1f);
    for(int i=0;i<24000;i++) render(&s,&in,&out);
    assert(result[0]>.47f && result[0]<=.481f);
}
static void checkLayout(void) {
    struct { UInt32 n; AudioBuffer buffers[3]; } data = {}, out = {};
    float unused[] = {1,1}, left[] = {0.1,0.3}, right[] = {-0.1,0.5}, a[2]={}, b[2]={};
    data.n=3;
    data.buffers[0]=(AudioBuffer){1,8,unused};
    data.buffers[1]=(AudioBuffer){1,8,left};
    data.buffers[2]=(AudioBuffer){1,8,right};
    out.n=2;
    out.buffers[0]=(AudioBuffer){1,8,a};
    out.buffers[1]=(AudioBuffer){1,8,b};
    RenderState s = {.current=1,.target=1,.inputIndex=1,.inputCount=2,.outputCount=2};
    render(&s,(AudioBufferList *)&data,(AudioBufferList *)&out);
    assert(!s.invalid && a[0]==left[0] && a[1]==left[1] && b[0]==right[0] && b[1]==right[1]);
    out.n=1;
    s.outputCount=1;
    render(&s,(AudioBufferList *)&data,(AudioBufferList *)&out);
    assert(!s.invalid && a[0]==0 && fabsf(a[1]-0.4f)<1e-6f);
    data.buffers[1].mData=NULL;
    render(&s,(AudioBufferList *)&data,(AudioBufferList *)&out);
    assert(s.invalid);
}
int main(void) {
    @autoreleasepool {
        checkGain();
        checkLayout();
        checkPeaks();
        assert([appKey(@"com.tencent.flue.helper",@"",@"") isEqual:chat]);
        assert([appKey(@"com.google.Chrome.helper.renderer",@"",@"") isEqual:chrome]);
        assert([appKey(@"com.apple.WebKit.GPU",@"",@"") isEqual:webkit]);
        assert([appKey(@"org.helper",@"org.test.Player",@"") isEqual:@"org.test.Player"]);
        assert([appKey(@"",@"",@"/bin/music") isEqual:@"/bin/music"]);
        assert(effectiveVolume(100,YES)==150);
        assert(effectiveVolume(150,YES)==225);
        assert(effectiveVolume(550,YES)==600);
        assert(effectiveVolume(100,NO)==100);
        assert(effectiveVolume(0,YES)==0);
        assert(effectiveVolume(54,YES)==81);
        Mixer *m = [Mixer new];
        [m refresh:@{chat:@54} boost:chrome enabled:NO];
        assert(m.tracks.count >= 3 && m.tracks[0].effective==54 && m.tracks[1].effective==100);
        assert([m.tracks[0].status isEqual:@"已暂停"]);
        [m stop];
        puts("PASS: 601 gain settings, mute, ramp, clipping, buffer checks, interleaved/planar/mono, process grouping, boost, paused scan");
    }
}
