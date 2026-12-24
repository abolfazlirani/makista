#ifndef Makista_Bridging_Header_h
#define Makista_Bridging_Header_h
#include <stdint.h>

// One finger in a MultitouchSupport frame: 96 bytes, offsets checked on macOS 27.3.1.
typedef struct {
    int32_t frame;
    double timestamp;
    int32_t path;
    int32_t state;
    int32_t finger, hand;
    float x, y;
    float vx, vy;
    float size, pressure;
    float angle, majorAxis, minorAxis;
    float reserved[6];
    float density;
} MakistaTouch;
_Static_assert(sizeof(MakistaTouch) == 96, "MultitouchSupport record size");

typedef int (*MakistaFrameCallback)(void *device, MakistaTouch *touches, int count, double timestamp, int frame);
#endif
