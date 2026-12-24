#pragma once
#include <stdbool.h>

// Layout of a contact as reported by the private MultitouchSupport.framework.
// Reverse-engineered; stable across macOS releases since 10.6, but not guaranteed.
typedef struct { float x, y; } MTPoint;
typedef struct { MTPoint position, velocity; } MTVector;

typedef struct {
    int frame;
    double timestamp;
    int identifier;
    int state;      // 1..7; 4 = touching
    int fingerID;
    int handID;
    MTVector normalized; // 0..1, origin bottom-left of the trackpad
    float size;
    int unknown1;
    float angle;
    float majorAxis;
    float minorAxis;
    MTVector millimeters;
    int unknown2[2];
    float density;
} MTContact;

// Called on a framework thread for every frame from any trackpad.
typedef void (*MTShimFrameHandler)(int deviceIndex, const MTContact *contacts, int count, double timestamp);

// Loads the framework, registers on every multitouch device. Returns device count, or -1 if the framework is missing.
int MTShimStart(MTShimFrameHandler handler);
void MTShimStop(void);
bool MTShimDeviceIsBuiltIn(int deviceIndex);

// Fires the trackpad's Taptic Engine on a device. Stronger and crisper than NSHapticFeedbackManager.
// `actuation` is a waveform ID (observed: 1-6 light to firm, 15-16 strongest).
// Returns false if the device has no actuator (e.g. an older Magic Trackpad) or it could not be opened.
bool MTShimActuate(int deviceIndex, int actuation, float intensity);
