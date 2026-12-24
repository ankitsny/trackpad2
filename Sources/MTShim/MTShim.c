#include "MTShim.h"
#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>

typedef void *MTDeviceRef;
typedef int (*MTContactCallback)(MTDeviceRef, MTContact *, int, double, int);

static CFArrayRef (*pCreateList)(void);
static void (*pRegister)(MTDeviceRef, MTContactCallback);
static void (*pUnregister)(MTDeviceRef, MTContactCallback);
static void (*pStart)(MTDeviceRef, int);
static void (*pStop)(MTDeviceRef);
static bool (*pIsBuiltIn)(MTDeviceRef);
static int (*pGetDeviceID)(MTDeviceRef, uint64_t *);
static CFTypeRef (*pActuatorCreate)(uint64_t);
static int (*pActuatorOpen)(CFTypeRef);
static int (*pActuatorClose)(CFTypeRef);
static int (*pActuate)(CFTypeRef, int32_t, uint32_t, float, float);

// One open actuator per device, created on first use.
#define MAX_DEVICES 8
static CFTypeRef actuators[MAX_DEVICES];

static CFArrayRef devices;
static MTShimFrameHandler frameHandler;

static int indexOf(MTDeviceRef device) {
    CFIndex n = devices ? CFArrayGetCount(devices) : 0;
    for (CFIndex i = 0; i < n; i++)
        if (CFArrayGetValueAtIndex(devices, i) == device) return (int)i;
    return -1;
}

static int onFrame(MTDeviceRef device, MTContact *contacts, int count, double timestamp, int frame) {
    (void)frame;
    if (frameHandler) frameHandler(indexOf(device), contacts, count, timestamp);
    return 0;
}

int MTShimStart(MTShimFrameHandler handler) {
    void *lib = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW);
    if (!lib) return -1;
    pCreateList = dlsym(lib, "MTDeviceCreateList");
    pRegister = dlsym(lib, "MTRegisterContactFrameCallback");
    pUnregister = dlsym(lib, "MTUnregisterContactFrameCallback");
    pStart = dlsym(lib, "MTDeviceStart");
    pStop = dlsym(lib, "MTDeviceStop");
    pIsBuiltIn = dlsym(lib, "MTDeviceIsBuiltIn");
    pGetDeviceID = dlsym(lib, "MTDeviceGetDeviceID");
    pActuatorCreate = dlsym(lib, "MTActuatorCreateFromDeviceID");
    pActuatorOpen = dlsym(lib, "MTActuatorOpen");
    pActuatorClose = dlsym(lib, "MTActuatorClose");
    pActuate = dlsym(lib, "MTActuatorActuate");
    if (!pCreateList || !pRegister || !pUnregister || !pStart || !pStop) return -1;

    frameHandler = handler;
    devices = pCreateList();
    CFIndex n = devices ? CFArrayGetCount(devices) : 0;
    for (CFIndex i = 0; i < n; i++) {
        MTDeviceRef d = (MTDeviceRef)CFArrayGetValueAtIndex(devices, i);
        pRegister(d, onFrame);
        pStart(d, 0);
    }
    return (int)n;
}

void MTShimStop(void) {
    for (int i = 0; i < MAX_DEVICES; i++) {
        if (!actuators[i]) continue;
        if (pActuatorClose) pActuatorClose(actuators[i]);
        CFRelease(actuators[i]);
        actuators[i] = NULL;
    }
    CFIndex n = devices ? CFArrayGetCount(devices) : 0;
    for (CFIndex i = 0; i < n; i++) {
        MTDeviceRef d = (MTDeviceRef)CFArrayGetValueAtIndex(devices, i);
        pUnregister(d, onFrame);
        pStop(d);
    }
    if (devices) CFRelease(devices);
    devices = NULL;
    frameHandler = NULL;
}

bool MTShimDeviceIsBuiltIn(int deviceIndex) {
    if (!devices || !pIsBuiltIn || deviceIndex < 0 || deviceIndex >= CFArrayGetCount(devices)) return false;
    return pIsBuiltIn((MTDeviceRef)CFArrayGetValueAtIndex(devices, deviceIndex));
}

static CFTypeRef actuatorFor(int deviceIndex) {
    if (deviceIndex < 0 || deviceIndex >= MAX_DEVICES || !devices || deviceIndex >= CFArrayGetCount(devices)) return NULL;
    if (actuators[deviceIndex]) return actuators[deviceIndex];
    if (!pGetDeviceID || !pActuatorCreate || !pActuatorOpen || !pActuate) return NULL;
    uint64_t deviceID = 0;
    if (pGetDeviceID((MTDeviceRef)CFArrayGetValueAtIndex(devices, deviceIndex), &deviceID) != 0 || deviceID == 0) return NULL;
    CFTypeRef actuator = pActuatorCreate(deviceID);
    if (!actuator) return NULL;
    if (pActuatorOpen(actuator) != 0) {
        CFRelease(actuator);
        return NULL;
    }
    actuators[deviceIndex] = actuator;
    return actuator;
}

bool MTShimActuate(int deviceIndex, int actuation, float intensity) {
    CFTypeRef actuator = actuatorFor(deviceIndex);
    return actuator && pActuate(actuator, actuation, 0, 0.0f, intensity) == 0;
}
