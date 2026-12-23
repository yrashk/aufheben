// Exercise the Lira parser and decision logic without JSON or a compression library.
#include <assert.h>
#include <stdint.h>
#include <string.h>
typedef uint64_t U;
#include "replay.h"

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
    struct replay_devices devices={load,compare,project,NULL};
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

    // Keep only 2 and 3. The last choice is a Boolean and cannot
    // supply a third integer. No scalar GMP device should be called.
    struct list_request list={.count=2,.high=6,.floor=5,.ceiling=5};
    devices.list=&list;
    const unsigned char prices[]={3,0,0,0,0,0,2,0,0,3,1,1};
    const unsigned char prefix[]={2,0,0,0,0,10,1,0,0,0,2,0,10,1,0,0,0,3};
    assert(replay(&devices,prices,sizeof prices,&work)==2);
    assert(list.sum==5 && list.length==sizeof prefix && !memcmp(work.tape,prefix,sizeof prefix));
    list.ceiling=4;
    assert(replay(&devices,prices,sizeof prices,&work)==1);
    list.count=3;
    assert(!replay(&devices,prices,sizeof prices,&work));
    list.count=2;
    assert(!replay(&devices,prices,sizeof prices-1,&work));
    list.count=0;
    list.floor=0;
    const unsigned char empty[4]={0};
    assert(replay(&devices,empty,sizeof empty,&work)==2);
    assert(list.sum==0 && list.length==4 && !memcmp(work.tape,empty,4));
    list.count=1;
    list.high=255;
    const unsigned char legacy[]={1,0,0,0,0,5,255};
    assert(replay(&devices,legacy,sizeof legacy,&work)==1);
    assert(list.values[0]==255 && list.length==12 && work.tape[11]==0);
    const unsigned char negative[]={1,0,0,0,0,0,255};
    assert(!replay(&devices,negative,sizeof negative,&work));
    // A false in the second slot becomes mandatory when the lower
    // length bound moves from one to two. The final forced stop may
    // be absent, but a missing ordinary stop is incompatible.
    const unsigned char marked[]={5,0,0,0,1,0,0,0,253,1,0,0,0,5,1,0};
    list=(struct list_request){.minimum=1,.maximum=3,.low=-5,.high=5,.floor=0,.ceiling=2};
    assert(replay(&devices,marked,sizeof marked,&work)==1);
    assert(list.count==1 && list.sum==-3 && list.twice_denominator==6);
    assert(work.tape[0]==3 && work.tape[5]==1 && work.tape[14]==0);
    list.minimum=2;
    assert(replay(&devices,marked,sizeof marked,&work)==2);
    assert(list.count==2 && list.sum==2 && list.twice_denominator==5);
    assert(work.tape[0]==5 && work.tape[14]==1 && work.tape[23]==0);
    const unsigned char no_stop[]={4,0,0,0,1,0,0,0,253,1,1,0,0,5};
    assert(!replay(&devices,no_stop,sizeof no_stop,&work));
    list.minimum=1;
    list.maximum=2;
    assert(replay(&devices,no_stop,sizeof no_stop,&work)==2);
    assert(work.tape[0]==5 && work.tape[23]==0);
    list.maximum=0;
    list.low=INT32_MIN;
    list.high=INT32_MAX;
    list.floor=-1;
    list.ceiling=-1;
    const unsigned char extremes[]={2,0,0,0,0,2,0,0,0,128,0,2,255,255,255,127};
    list.count=2;
    assert(replay(&devices,extremes,sizeof extremes,&work)==2);
    assert(list.values[0]==INT32_MIN && list.values[1]==INT32_MAX && list.sum==-1);
    list.count=1;
    const unsigned char too_big[]={1,0,0,0,0,7,0,0,0,128};
    assert(!replay(&devices,too_big,sizeof too_big,&work));
    // 128 full-width values, each with a continuation, plus the final stop.
    unsigned char batch[6+12*128]={1,1};
    for (int i=0;i<128;i++) {
        const unsigned char entry[]={1,1,0,10,4,0,0,0,0,0,0,128};
        memcpy(batch+4+12*i,entry,sizeof entry);
    }
    batch[sizeof batch-2]=1;
    list=(struct list_request){.maximum=128,.low=INT32_MIN,.high=0,
                              .floor=128LL*INT32_MIN,.ceiling=128LL*INT32_MIN};
    assert(replay(&devices,batch,sizeof batch,&work)==2);
    assert(list.count==128 && list.values[127]==INT32_MIN && list.sum==list.floor);
    assert(list.length==sizeof batch && !memcmp(work.tape,batch,sizeof batch));
    list.maximum=127;
    assert(replay(&devices,batch,sizeof batch,&work)==1);
    assert(list.count==127 && list.length==sizeof batch-12 && !work.tape[list.length-1]);
    list.maximum=129;
    assert(!replay(&devices,batch,sizeof batch,&work));
    list.maximum=0;
    list.count=129;
    assert(!replay(&devices,batch,sizeof batch,&work));
    unsigned char readings[]={4,0,0,0,0,0,2,0,0,1,0,0,5,0,0,0};
    list=(struct list_request){.counted=2,.high=10,.floor=2,.ceiling=2};
    assert(replay(&devices,readings,sizeof readings,&work)==2);
    assert(list.count==3 && list.element_limit==5 && work.tape[0]==3 && list.values[2]==5);
    list.divisor=3;
    assert(!replay(&devices,readings,sizeof readings,&work));
    list.divisor=2;
    assert(replay(&devices,readings,sizeof readings,&work)==2);
    // The count is two, the readings sum to six and the suffix is unused.
    list.sum_readings=1;
    list.divisor=3;
    list.floor=list.ceiling=6;
    readings[15]=9;
    assert(replay(&devices,readings,sizeof readings,&work)==2 && list.sum==6);
    list.ceiling=5;
    list.floor=0;
    assert(replay(&devices,readings,sizeof readings,&work)==1);
    list.divisor=4;
    assert(!replay(&devices,readings,sizeof readings,&work));
    readings[6]=0;
    assert(replay(&devices,readings,sizeof readings,&work)==2 && list.sum==0);
    list=(struct list_request){.counted=2,.high=10,.floor=2,.ceiling=2};
    readings[15]=0;
    readings[6]=3;
    assert(!replay(&devices,readings,sizeof readings,&work));
    list.counted=1;
    assert(replay(&devices,readings,sizeof readings,&work)==1);
    assert(list.count==4 && list.values[3]==0);
    readings[6]=0;
    assert(replay(&devices,readings,sizeof readings,&work)==1 && list.count==1);
    unsigned char full[4+4+1024*3]={1,4,0,0,0,1,0,4};
    list=(struct list_request){.counted=2,.high=1024,.floor=1024,.ceiling=1024};
    full[sizeof full-1]=1;
    assert(replay(&devices,full,sizeof full,&work)==2);
    assert(list.count==1025 && list.element_limit==1 && list.values[1024]==1);
    full[6]=1;
    list.high=1025;
    assert(!replay(&devices,full,sizeof full,&work));
    assert(loads==3);
}
