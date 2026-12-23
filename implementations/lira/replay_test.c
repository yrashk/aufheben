// Exercise the Lira parser and decision logic without JSON or a compression library.
#include <assert.h>
#include <stdint.h>
#include <string.h>
typedef uint64_t U;
struct workspace { U remaining[101]; unsigned char tape[4106]; };
struct replay_devices {
    void (*load)(const unsigned char *,U,U);
    int64_t (*compare)(U,U);
    U (*map)(void);
};
extern U replay(struct replay_devices *, const unsigned char *, U, struct workspace *);
static int values[6], loads;
static void load(const unsigned char *data, U len, U negative) {
    assert(len==1);
    values[0]=data[0]-(negative ? 256 : 0);
    loads++;
}
static int64_t compare(U i,U j) { return values[i]-values[j]; }
static U project(void) { values[3]=values[0]+1; return 2; }

int main(void) {
    struct workspace work;
    struct replay_devices devices={load,compare,project};
    unsigned char data[]={2,0,0,0,0,0,1,1,1}; // signed byte 1, Boolean true
    const unsigned char expected[]={1,0,0,0,0,10,1,0,0,0,1};
    values[1]=0; values[2]=1;
    values[4]=values[5]=2;
    assert(replay(&devices,data,sizeof data,&work)==2);
    assert(!memcmp(work.tape,expected,sizeof expected));
    values[5]=1;
    values[4]=1;
    assert(replay(&devices,data,sizeof data,&work)==1);
    values[2]=0;
    assert(replay(&devices,data,sizeof data,&work)==0);
    values[2]=1;
    assert(replay(&devices,data,sizeof data-1,&work)==0);
    const unsigned char reversed[]={2,0,0,0,1,1,0,0,1};
    assert(replay(&devices,reversed,sizeof reversed,&work)==0);
    assert(loads==3);
    // The declared length of a string counts 32-bit code points.
    const unsigned char short_text[]={2,0,0,0,0,0,1,4,255,255,255,255};
    assert(replay(&devices,short_text,sizeof short_text,&work)==0);
    assert(loads==3);
}
