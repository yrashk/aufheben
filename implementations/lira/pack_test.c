// Exercise pack.fi directly. The C side independently inflates its output.
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <zlib.h>

extern uint64_t pack(void *, const unsigned char *, uint64_t, unsigned char *);

static size_t check(const unsigned char *data, size_t size) {
    uint64_t scratch[6250]={0};
    unsigned char output[1026], plain[1024];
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
    assert(edge(47,7)==0);
    assert(edge(47,8)==47);
    assert(edge(48,20)==0);
    assert(edge(48,22)==48);
    unsigned char body[1024];
    for (int size=9;size<=1024;size++) {
        for (int i=0;i<size;i++) body[i]=(unsigned char)(i%13);
        if (size>=64) assert(check(body,size)>0);
        else check(body,size);
        for (int i=0;i<size;i++) body[i]=(unsigned char)(73*i+53);
        check(body,size);
    }
    puts("Lira fixed and dynamic blocks, ties and inflation passed");
}
