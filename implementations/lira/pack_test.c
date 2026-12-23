// Exercise pack.fi directly. The C side independently inflates its output.
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <zlib.h>

extern uint64_t pack(void *, const unsigned char *, uint64_t, unsigned char *);

static size_t check(const unsigned char *data, size_t size) {
    uint64_t scratch[18750]={0};
    unsigned char output[8194], plain[8192];
    memset(output,0xa5,sizeof output);
    size_t n=pack(scratch,data,size,output);
    assert(output[size+1]==0xa5);
    if (n) {
        assert(n<=size && output[0]==1);
        assert((output[3]&7)==(size<48 ? 3 : 5));
        unsigned long len=sizeof plain;
        assert(uncompress(plain,&len,output+1,n-1)==Z_OK);
        assert(len==size && !memcmp(plain,data,len));
    }
    return n;
}

static size_t edge(int size, int prefix) {
    unsigned char body[48]={1,0,0,0,0,10};
    body[6]=size-10;
    for (int i=0;i<size-11-prefix;i++) body[10+prefix+i]=(unsigned char)(73*i+53);
    body[size-1]=1;
    return check(body,size);
}

int main(void) {
    // F258. Build the reduced signed recording and check the exact stream.
    const int16_t xs[]={-63,-1811,6103,428,28664,-128,-2603,-2218,32766,417,-6769,2983,-8,12456,27038,-2876,-371,6469,2019,-407,-29,-20379,-24741,335,-981,-32768,20419,-571,17403,8989,-3263};
    unsigned char tape[4+8*31]={31}, packed[sizeof tape+1];
    uint64_t scratch[18750]={0};
    size_t end=4;
    for (int i=0;i<31;i++) {
        int width=xs[i]>=-128 && xs[i]<=127 ? 1 : 2;
        tape[end+1]=10;
        tape[end+2]=width;
        memcpy(tape+end+6,xs+i,width);
        end+=6+width;
    }
    const unsigned char expected[]={
        1,120,156,53,206,63,10,130,112,20,192,113,109,9,236,0,
        209,16,13,141,45,93,33,162,217,173,165,185,193,169,35,212,
        5,194,27,40,78,58,56,120,5,81,143,32,30,64,28,157,
        84,20,212,31,254,224,251,243,13,239,195,131,247,239,164,201,
        48,116,153,98,205,216,72,234,1,139,61,134,58,14,31,218,
        126,148,121,135,207,30,197,23,61,213,110,87,232,239,24,83,
        91,131,43,58,22,166,45,254,5,62,14,88,110,209,18,140,
        151,148,239,8,95,46,154,234,218,101,194,245,187,196,196,108,
        198,241,142,199,51,222,154,5,194,226,34,76,
    };
    assert(pack(scratch,tape,end,packed)==sizeof expected);
    assert(!memcmp(expected,packed,sizeof expected));
    assert(edge(47,7)==0);
    assert(edge(47,8)==47);
    assert(edge(48,20)==0);
    assert(edge(48,22)==48);
    // Repeat A..K after 1,990 bytes. The match needs distance symbol 21.
    unsigned char body[2048]={1,0,0,0,0,10,246,7}, result[2049];
    memcpy(body+10,"ABCDEFGHIJK",11);
    memcpy(body+2000,"ABCDEFGHIJK",11);
    body[2047]=1;
    const unsigned char far[]={
        1,120,156,237,213,57,13,0,32,16,69,193,191,21,9,174,184,
        47,255,86,168,193,2,37,201,27,19,99,186,252,118,82,136,41,
        151,218,250,152,75,0,0,224,39,143,139,219,1,167,22,7,14,
    };
    memset(scratch,0,sizeof scratch);
    assert(pack(scratch,body,sizeof body,result)==sizeof far);
    assert(!memcmp(result,far,sizeof far));
    for (int size=9;size<=2048;size++) {
        for (int i=0;i<size;i++) body[i]=(unsigned char)(i%13);
        if (size>=64) assert(check(body,size)>0);
        else check(body,size);
        for (int i=0;i<size;i++) body[i]=(unsigned char)(73*i+53);
        check(body,size);
    }
    // Copy a unique prefix at a distance requiring symbol 25.
    unsigned char long_body[8192]={0};
    memcpy(long_body+10,"ABCDEFGHIJK",11);
    memcpy(long_body+7010,"ABCDEFGHIJK",11);
    assert(check(long_body,sizeof long_body)>0);
    for (int i=0;i<8192;i++) long_body[i]=(unsigned char)(i*73+(i>>4));
    check(long_body,sizeof long_body);
    puts("Lira fixed and dynamic blocks, ties and inflation passed");
}
