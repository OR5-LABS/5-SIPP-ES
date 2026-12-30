// Random lockstep for 5-SIPP-ES: M/S/U, PMP, delegation, CLIC, misaligned traps. ISS written independently of the RTL.
// Usage: sim <first seed> <seeds> <instructions per seed> <feature mask>; 0x17FF = everything (see run.sh).
#include "Vdut.h"
#include "Vdut___024root.h"
#include "verilated.h"
#include <cstdio>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <random>
typedef uint32_t u32; typedef int32_t s32; typedef uint64_t u64; typedef int64_t s64;
#define MEMB 0x40000u
enum{F_IRQ=1,F_CLIC=2,F_WAIT=4,F_PMPX=8,F_MPRV=16,F_NOCSR=32,F_PRIV=64,F_PMP=128,F_NAPOT=256,F_TORLOCK=512,F_WFI=1024,F_OLDWFI=2048,F_SMC=4096,F_NOAMO=8192,F_NOINST=16384};
static u32 F=0;
struct St{u32 a,d,m;};
struct ISS{
  uint8_t m[MEMB]; u32 x[32]={0}; u32 pc=0; int pr=3; u32 mst=0x1800,medeleg=0,mideleg=0,mie=0,mipsw=0,mtvec=0,mtvt=0,mscr=0,mepc=0,mcause=0,mtval=0,stvec=0,sscr=0,sepc=0,scause=0,stval=0; uint8_t cfg[8]={0}; u32 pa[8]={0}; u64 inst=0; u32 mcen=0,scen=0; bool rv=false; u32 ra=0; int mil=0; int ms[8]; int msp=0;
  std::deque<St> st; bool we,trapped; u32 rd,val,oa,ob;
  u32 rw(u32 a){u32 v=0;for(int i=0;i<4;i++)v|=m[(a+i)%MEMB]<<(8*i);return v;}
  void sb(u32 a,u32 v,int n){u32 d=0,k=0;for(int i=0;i<n;i++){m[(a+i)%MEMB]=v>>(8*i);int s=8*((a+i)&3);d|=((v>>(8*i))&255)<<s;k|=255u<<s;}st.push_back({a&~3u,d,k});}
  bool pmp1(u32 w,int acc,int p){ // w: word address
    for(int i=0;i<8;i++){int A=(cfg[i]>>3)&3;bool h=false;u32 a=pa[i]; if(A==1)h=w>=(i?pa[i-1]&0x3fffffff:0)&&w<(a&0x3fffffff); else if(A==2)h=w==(a&0x3fffffff); else if(A==3){u64 b=a&0x3fffffff;int t=0;while(t<30&&(b>>t&1))t++; h=((u64)w>>(t+1))==(b>>(t+1));}
      if(h){ if(p==3&&!(cfg[i]&0x80))return true; return (cfg[i]>>acc)&1; } }
    return p==3; }
  int dpr(){return (mst>>17&1)?(mst>>11&3):pr;}
  void trap(u32 c,u32 tv,u32 epc){ bool in=c>>31; u32 k=c&31; bool s=pr<3&&(((in?mideleg:medeleg)>>k)&1);
    if(s){sepc=epc;scause=c;stval=tv;mst=(mst&~0x20u)|((mst&2)<<4);mst&=~2u;mst=(mst&~0x100u)|((pr&1)<<8);pr=1;pc=(stvec&~3u)+((in&&(stvec&1))?4*k:0);}
    else{mepc=epc;mcause=c;mtval=tv;mst=(mst&~0x80u)|((mst&8)<<4);mst&=~8u;mst=(mst&~0x1800u)|pr<<11;pr=3;pc=(mtvec&~3u)+((in&&(mtvec&1))?4*k:0);} trapped=true; rv=false; }
  // the interrupt that must be taken for a set of pending lines, or 0 (MSI 3, MTI 7, SEI 9 are driven)
  u32 best(u32 lines){ static const u32 ord[]={11,3,7,9,1,5}; for(int lvl=0;lvl<2;lvl++)for(u32 k:ord)if((lines>>k&1)&&(int)(mideleg>>k&1)==lvl&&irq_ok(k))return k; return 0; }
  bool iswfi(){u32 i=rw(pc);return i==0x10500073&&!(pr==0||(pr<3&&(mst>>21&1)));}
  bool irq_ok(u32 c){ if(!(mie>>c&1))return false; bool d=mideleg>>c&1; if(!d)return pr<3||(mst&8); return pr==0||(pr==1&&(mst&2)); }
  void irq(u32 c){ if(F&F_OLDWFI&&iswfi())pc+=4; trap(0x80000000u|c,0,pc); }
  bool clic_ok(int lv){return lv>mil&&(pr<3||(mst&8));}
  void clic(int id,int lv){ if(F&F_OLDWFI&&iswfi())pc+=4; mepc=pc;mcause=0x80000000u|((lv>>4)<<4)|id;mst=(mst&~0x80u)|((mst&8)<<4);mst&=~8u;mst=(mst&~0x1800u)|pr<<11;pr=3; if(msp<8)ms[msp++]=mil; mil=lv; pc=rw(mtvt+4*id)&~1u; }
  static const u32 SM=0x00000122; 
  bool csr(u32 a,u32&v){ switch(a){case 0x100:v=mst&SM;break;case 0x104:v=mie&mideleg;break;case 0x105:v=stvec;break;case 0x140:v=sscr;break;case 0x141:v=sepc;break;case 0x142:v=scause;break;case 0x143:v=stval;break;case 0x180:v=0;break;
     case 0x300:v=mst;break;case 0x301:v=0x40141105;break;case 0x302:v=medeleg;break;case 0x303:v=mideleg;break;case 0x304:v=mie;break;case 0x305:v=mtvec;break;case 0x307:v=mtvt;break;case 0x340:v=mscr;break;case 0x341:v=mepc;break;case 0x342:v=mcause;break;case 0x343:v=mtval;break;
     case 0x3A0:case 0x3A1:{v=0;for(int i=0;i<4;i++)v|=cfg[(a&1)*4+i]<<(8*i);break;} case 0x306:v=mcen;break;case 0x106:v=scen;break;case 0xC02:case 0xC82:if(pr<3&&(!(mcen&4)||(pr==0&&!(scen&4))))return false;v=a==0xC02?(u32)inst:inst>>32;break;case 0xB02:v=(u32)inst;break;case 0xB82:v=inst>>32;break;case 0xF11:case 0xF12:case 0xF14:v=0;break;case 0xF13:v=0x10000;break;
     default: if(a>=0x3B0&&a<0x3B8){v=pa[a-0x3B0];break;} return false;} return true; }
  void csrw(u32 a,u32 v){ switch(a){case 0x100:mst=(mst&~SM)|(v&SM);break;case 0x104:mie=(mie&~mideleg)|(v&mideleg);break;case 0x105:stvec=v&~2u;break;case 0x140:sscr=v;break;case 0x141:sepc=v&~1u;break;case 0x142:scause=v;break;case 0x143:stval=v;break;
     case 0x300:{u32 k=0x006019AA|((F&F_MPRV)?0x20000:0); u32 o=mst; mst=(mst&~k)|(v&k); if((mst>>11&3)==2)mst=(mst&~0x1800u)|(o&0x1800);break;} case 0x302:medeleg=v&0x3FE;break;case 0x303:mideleg=v&0x222;break;case 0x304:mie=v&0xAAA;break;case 0x305:mtvec=v&~2u;break;case 0x307:mtvt=v&~63u;break;case 0x306:mcen=v&5;break;case 0x106:scen=v&5;break;case 0x340:mscr=v;break;case 0x341:mepc=v&~1u;break;case 0x342:mcause=v;break;case 0x343:mtval=v;break;
     case 0x3A0:case 0x3A1:for(int i=0;i<4;i++){int j=(a&1)*4+i;if(!(cfg[j]&0x80)){ u32 b=(v>>(8*i))&0x9F; if(!(b&1))b&=~2u; cfg[j]=b; }}break;
     default: if(a>=0x3B0&&a<0x3B8){int i=a-0x3B0; bool l=cfg[i]&0x80; if(i<7&&(F&F_TORLOCK)&&(cfg[i+1]&0x80)&&((cfg[i+1]>>3)&3)==1)l=true; if(!l)pa[i]=v;} } }
  static int sx(u32 v,int b){return (s32)(v<<(32-b))>>(32-b);}
  static u32 enc(u32 f7,u32 r2,u32 r1,u32 f3,u32 r,u32 op){return f7<<25|r2<<20|r1<<15|f3<<12|r<<7|op;}
  static u32 rvc(u32 c){ u32 op=c&3,f=c>>13; auto b=[&](int h,int l){return (c>>l)&((1u<<(h-l+1))-1);}; u32 r=b(11,7),r2=b(6,2),rp=8+b(4,2),r1p=8+b(9,7);
    auto I=[&](s32 im,u32 r1,u32 f3,u32 d,u32 o){return ((u32)im<<20)|r1<<15|f3<<12|d<<7|o;};
    auto Sx=[&](u32 im,u32 rs2,u32 r1,u32 f3){return (im>>5)<<25|rs2<<20|r1<<15|f3<<12|(im&31)<<7|0x23;};
    auto J=[&](s32 o,u32 d){u32 u=o;return ((u>>20)&1)<<31|((u>>1)&0x3ff)<<21|((u>>11)&1)<<20|((u>>12)&255)<<12|d<<7|0x6f;};
    auto B=[&](s32 o,u32 r1,u32 f3){u32 u=o;return ((u>>12)&1)<<31|((u>>5)&63)<<25|r1<<15|f3<<12|((u>>1)&15)<<8|((u>>11)&1)<<7|0x63;};
    s32 i6=sx(b(12,12)<<5|b(6,2),6);
    if(op==0){ if(f==0){u32 im=b(10,7)<<6|b(12,11)<<4|b(5,5)<<3|b(6,6)<<2;return im?I(im,2,0,rp,0x13):0;}
      u32 im=b(5,5)<<6|b(12,10)<<3|b(6,6)<<2; if(f==2)return I(im,r1p,2,rp,3); if(f==6)return Sx(im,rp,r1p,2);
      if(f==4){u32 k=b(12,10),ub=b(6,6)|b(5,5)<<1,uh=b(5,5)<<1; if(k==0)return I(ub,r1p,4,rp,3); if(k==1)return I(uh,r1p,b(6,6)?1:5,rp,3); if(k==2)return Sx(ub,rp,r1p,0); if(k==3&&!b(6,6))return Sx(uh,rp,r1p,1);} return 0;}
    if(op==1){ s32 j=sx(b(12,12)<<11|b(8,8)<<10|b(10,9)<<8|b(6,6)<<7|b(7,7)<<6|b(2,2)<<5|b(11,11)<<4|b(5,3)<<1,12);
      s32 br=sx(b(12,12)<<8|b(6,5)<<6|b(2,2)<<5|b(11,10)<<3|b(4,3)<<1,9);
      switch(f){case 0:return I(i6,r,0,r,0x13);case 1:return J(j,1);case 2:return I(i6,0,0,r,0x13);
       case 3: if(r==2){s32 q=sx(b(12,12)<<9|b(4,3)<<7|b(5,5)<<6|b(2,2)<<5|b(6,6)<<4,10);return q?I(q,2,0,2,0x13):0;} return i6?(((u32)i6)<<12)|r<<7|0x37:0;
       case 4:{u32 k=b(11,10);u32 sh=b(6,2); if(k<2&&b(12,12))return 0; if(k==0)return I(sh,r1p,5,r1p,0x13);if(k==1)return I(0x400|sh,r1p,5,r1p,0x13);if(k==2)return I(i6,r1p,7,r1p,0x13);
         u32 q=b(6,5); if(b(12,12)){ if(q==2)return enc(1,rp,r1p,0,r1p,0x33); if(q==3)switch(b(4,2)){case 0:return I(255,r1p,7,r1p,0x13);case 1:return I(0x604,r1p,1,r1p,0x13);case 2:return enc(4,0,r1p,4,r1p,0x33);case 3:return I(0x605,r1p,1,r1p,0x13);case 5:return I(-1,r1p,4,r1p,0x13);} return 0;}
         return q==0?enc(32,rp,r1p,0,r1p,0x33):enc(0,rp,r1p,q==1?4:q==2?6:7,r1p,0x33);}
       case 5:return J(j,0);case 6:return B(br,r1p,0);case 7:return B(br,r1p,1);} }
    if(op==2){ if(f==0)return b(12,12)?0:I(r2,r,1,r,0x13); if(f==2)return r?I(b(3,2)<<6|b(12,12)<<5|b(6,4)<<2,2,2,r,3):0;
      if(f==6)return Sx(b(8,7)<<6|b(12,9)<<2,r2,2,2);
      if(f==4){ if(!b(12,12)){ if(!r2)return r?I(0,r,0,0,0x67):0; return enc(0,r2,0,0,r,0x33);} if(!r&&!r2)return 0x00100073; if(!r2)return I(0,r,0,1,0x67); return enc(0,r2,r,0,r,0x33);} }
    return 0; }
  void step(){ we=false;trapped=false; u32 p=pc; u32 h=m[p%MEMB]|m[(p+1)%MEMB]<<8; bool c=(h&3)!=3;
    if(F&F_PMPX){ if(!pmp1(p>>2,2,pr)){trap(1,p,p);return;} if(!c&&(p&2)&&!pmp1((p>>2)+1,2,pr)){trap(1,p+2,p);return;} }
    u32 i,raw,len; if(!c){i=raw=rw(p);len=4;}else{i=rvc(h);raw=h;len=2;}
    u32 op=i&127,d=(i>>7)&31,f3=(i>>12)&7,r1=(i>>15)&31,r2=(i>>20)&31,f7=i>>25; u32 A=x[r1],B=x[r2]; oa=A;ob=B; u32 n=p+len; s32 im=(s32)i>>20; u32 r=0; bool w=false;
    auto ill=[&]{trap(2,raw,p);};
    switch(op){
     case 0x37:r=i&~0xfffu;w=1;break; case 0x17:r=p+(i&~0xfffu);w=1;break;
     case 0x6f:{u32 o=((i>>21)&0x3ff)<<1|((i>>20)&1)<<11|((i>>12)&255)<<12; o=sx(o|((i>>31)<<20),21); r=n;w=1;n=p+o;break;}
     case 0x67: if(f3){ill();return;} r=n;w=1;n=(A+im)&~1u;break;
     case 0x63:{u32 o=((i>>8)&15)<<1|((i>>25)&63)<<5|((i>>7)&1)<<11|(i>>31)<<12;o=sx(o,13);bool t; switch(f3){case 0:t=A==B;break;case 1:t=A!=B;break;case 4:t=(s32)A<(s32)B;break;case 5:t=(s32)A>=(s32)B;break;case 6:t=A<B;break;case 7:t=A>=B;break;default:ill();return;} if(t)n=p+o;break;}
     case 3:{ if(f3==3||f3>5){ill();return;} u32 a=A+im; if(a&((1u<<(f3&3))-1)){trap(4,a,p);return;} if(!pmp1(a>>2,0,dpr())){trap(5,a,p);return;} u32 v=rw(a);w=1;switch(f3){case 0:r=sx(v&255,8);break;case 1:r=sx(v&65535,16);break;case 2:r=v;break;case 4:r=v&255;break;case 5:r=v&65535;break;}break;}
     case 0x23:{u32 a=A+sx((i>>25)<<5|d,12); if(f3>2){ill();return;} if(a&((1u<<f3)-1)){trap(6,a,p);return;} if(!pmp1(a>>2,1,dpr())){trap(7,a,p);return;} sb(a,B,1<<f3);break;}
     case 0x13:{u32 sh=r2;w=1;switch(f3){case 0:r=A+im;break;case 2:r=(s32)A<im;break;case 3:r=A<(u32)im;break;case 4:r=A^im;break;case 6:r=A|im;break;case 7:r=A&im;break;
        case 1: if(f7==0)r=A<<sh;else if(f7==0x30){switch(sh){case 0:r=A?__builtin_clz(A):32;break;case 1:r=A?__builtin_ctz(A):32;break;case 2:r=__builtin_popcount(A);break;case 4:r=sx(A&255,8);break;case 5:r=sx(A&65535,16);break;default:ill();return;}}else{ill();return;}break;
        case 5: if(f7==0)r=A>>sh;else if(f7==0x20)r=(s32)A>>sh;else if(f7==0x30)r=sh?(A>>sh|A<<(32-sh)):A;else if(f7==0x14&&sh==7){r=0;for(int k=0;k<4;k++)if((A>>(8*k))&255)r|=255u<<(8*k);}else if(f7==0x34&&sh==24)r=__builtin_bswap32(A);else{ill();return;}break;}break;}
     case 0x33:{w=1;u32 sh=B&31; switch(f7<<3|f3){case 0:r=A+B;break;case 0x100:r=A-B;break;case 1:r=A<<sh;break;case 2:r=(s32)A<(s32)B;break;case 3:r=A<B;break;case 4:r=A^B;break;case 5:r=A>>sh;break;case 0x105:r=(s32)A>>sh;break;case 6:r=A|B;break;case 7:r=A&B;break;
        case 8:r=A*B;break;case 9:r=((s64)(s32)A*(s32)B)>>32;break;case 10:r=((s64)(s32)A*(u64)B)>>32;break;case 11:r=((u64)A*B)>>32;break;
        case 12:r=!B?~0u:(A==0x80000000u&&B==~0u)?A:(u32)((s32)A/(s32)B);break;case 13:r=B?A/B:~0u;break;case 14:r=!B?A:(A==0x80000000u&&B==~0u)?0:(u32)((s32)A%(s32)B);break;case 15:r=B?A%B:A;break;
        case 0x104:r=~(A^B);break;case 0x106:r=A|~B;break;case 0x107:r=A&~B;break;
        case 0x2C:r=(s32)A<(s32)B?A:B;break;case 0x2D:r=A<B?A:B;break;case 0x2E:r=(s32)A>(s32)B?A:B;break;case 0x2F:r=A>B?A:B;break;
        case 0x181:r=sh?(A<<sh|A>>(32-sh)):A;break;case 0x185:r=sh?(A>>sh|A<<(32-sh)):A;break;
        case 0x24: if(r2){ill();return;} r=A&65535;break;
        default:ill();return;}break;}
     case 0x0b: if(f7||f3){ill();return;} w=1; for(int k=0;k<4;k++)r+=(s32)(int8_t)(A>>(8*k))*(int8_t)(B>>(8*k)); break;
     case 0x2f:{ if(f3!=2){ill();return;} u32 f5=i>>27; if(f5==2){if(r2){ill();return;} } else if(f5!=3&&f5!=1&&(f5&3)){ill();return;} u32 a=A; bool lr=f5==2,sc=f5==3; if(a&3){trap(lr?4:6,a,p);return;} bool okr=pmp1(a>>2,0,dpr()),okw=pmp1(a>>2,1,dpr()); if(lr){if(!okr){trap(5,a,p);return;}}else if(!okw||(!sc&&!okr)){trap(7,a,p);return;}
        u32 v=rw(a); w=1; if(lr){r=v;rv=1;ra=a;break;} if(sc){ if(rv&&ra==a){sb(a,B,4);r=0;}else r=1; rv=false;break;}
        u32 q; switch(f5){case 1:q=B;break;case 0:q=v+B;break;case 4:q=v^B;break;case 12:q=v&B;break;case 8:q=v|B;break;case 16:q=(s32)v<(s32)B?v:B;break;case 20:q=(s32)v>(s32)B?v:B;break;case 24:q=v<B?v:B;break;default:q=v>B?v:B;break;} r=v;sb(a,q,4);break;}
     case 0x0f:if(f3>1){ill();return;}break;
     case 0x73:{ if(!f3){ if(i==0x73){trap(pr==0?8:pr==1?9:11,0,p);return;} if(i==0x100073){trap(3,p,p);return;}
          if(i==0x30200073){ if(pr<3){ill();return;} n=mepc; int np=mst>>11&3; mst=(mst&~8u)|((mst>>4)&8);mst|=0x80;mst&=~0x1800u;if(np!=3)mst&=~0x20000u;pr=np; if(msp)mil=ms[--msp];else mil=0; break;}
          if(i==0x10200073){ if(pr==0||(pr==1&&(mst>>22&1))){ill();return;} n=sepc; int np=mst>>8&1; mst=(mst&~2u)|((mst>>4)&2);mst|=0x20;mst&=~0x100u;mst&=~0x20000u;pr=np;break;}
          if(i==0x10500073){ if(pr==0||(pr<3&&(mst>>21&1))){ill();return;} break;} if(f7==9&&!d&&pr>0&&!(pr==1&&(mst>>20&1)))break; ill();return;}
        if(f3==4){ill();return;} u32 a=i>>20,v; u32 s=(f3&4)?r1:A; bool wr=((f3&3)==1)||r1; if((int)((a>>8)&3)>pr||(wr&&(a>>10)==3)||(a==0x180&&pr==1&&(mst>>20&1))){ill();return;} if(!csr(a,v)){ if(F&F_NOCSR){ill();return;} v=0;} r=v;w=1; if(wr){u32 q=(f3&3)==1?s:(f3&3)==2?v|s:v&~s; if(a==0xB02){inst=(inst>>32<<32|q)-1;}else if(a==0xB82){inst=((u64)q<<32|(u32)inst)-1;}else csrw(a,q);} break;}
     default:ill();return;}
    inst++; if(w&&d){x[d]=r;we=1;rd=d;val=r;} pc=n; }
};
struct Gen{ std::mt19937 g; uint8_t*m; u32 pc; Gen(u32 s,uint8_t*mm):g(s),m(mm),pc(0){} u32 R(u32 n){return g()%n;}
  void h(u32 v){m[pc]=v;m[pc+1]=v>>8;pc+=2;} void w(u32 v){h(v&65535);h(v>>16);}
  u32 rd(){u32 r;do r=R(4)?5+R(14):R(32);while((r>=1&&r<=4)||r==8||r==9||r==27);return r;} u32 rs(){return R(3)?5+R(14):R(32);}
  static u32 I(s32 im,u32 a,u32 f,u32 d,u32 o){return (u32)im<<20|a<<15|f<<12|d<<7|o;}
  static u32 Bt(s32 o,u32 a,u32 b,u32 f){u32 u=o;return ((u>>12)&1)<<31|((u>>5)&63)<<25|b<<20|a<<15|f<<12|((u>>1)&15)<<8|((u>>11)&1)<<7|0x63;}
  static u32 Jt(s32 o,u32 d){u32 u=o;return ((u>>20)&1)<<31|((u>>1)&0x3ff)<<21|((u>>11)&1)<<20|((u>>12)&255)<<12|d<<7|0x6f;}
  static u32 Sw(s32 im,u32 r2,u32 a,u32 f){u32 u=im;return ((u>>5)&127)<<25|r2<<20|a<<15|f<<12|(u&31)<<7|0x23;}
  static u32 C(u32 a,u32 s,u32 f,u32 d){return a<<20|s<<15|f<<12|d<<7|0x73;}
  void li(u32 r,u32 v){ w((v+0x800)&~0xfffu|r<<7|0x37); w(I((s32)(v<<20)>>20,r,0,r,0x13)); }
  s32 off(u32 f){ s32 o=R(64); if(R(8))o&=~((1<<(f&3))-1); return o; }
  void simple(){
    static const u32 f7s[]={0,0x20,1,1,1,5,5,0x30,0x20,4};
    switch(R(22)){
     case 0:case 1:case 2:case 3:{u32 f7=f7s[R(10)],f3=R(8); w(f7<<25|rs()<<20|rs()<<15|f3<<12|rd()<<7|0x33);break;}
     case 4:case 5:case 6:{static const u32 f3s[]={0,2,3,4,6,7};w(I(R(4096),rs(),f3s[R(6)],rd(),0x13));break;}
     case 7:{static const u32 a[]={0,0x20,0x30,0x30};w(a[R(4)]<<25|R(32)<<20|rs()<<15|(R(2)?1:5)<<12|rd()<<7|0x13);break;}
     case 8:case 9:case 10:{static const u32 f3s[]={0,1,2,2,4,5};u32 f=f3s[R(6)];w(I(off(f),R(6)?8:9,f,rd(),3));break;}
     case 11:case 12:{u32 f=R(3);w(Sw(off(f),rs(),R(6)?8:9,f));break;}
     case 13:if(F&F_NOAMO){w(0x13);break;}{static const u32 f5[]={1,0,4,12,8,16,20,24,28,2,3,3};u32 f=f5[R(12)];w(f<<27|(f==2?0:rs())<<20|(R(8)?8:9)<<15|2<<12|rd()<<7|0x2f);break;}
     case 14:w((g()&~0xfffu)|rd()<<7|(R(2)?0x37:0x17));break;
     case 15:{u32 r=rd();if(!r)r=5;h(1|r<<7|R(2)<<14|R(32)<<2|R(2)<<12);break;}
     case 16:{u32 r=rd(),q=5+R(14);if(!r)r=6;h(2|4<<13|R(2)<<12|r<<7|q<<2);break;}
     case 17:{u32 r=2+R(6);h(1|4<<13|3<<10|r<<7|R(4)<<5|R(8)<<2);break;}
     case 18:{u32 k=R(4);u32 im=(R(2)<<5)|(R(8)<<10)|(R(2)<<6); if(k==0)h(0|2<<13|im|0<<7|(2+R(6))<<2);else if(k==1)h(0|6<<13|im|0<<7|R(8)<<2);else if(k==2)h(2|2<<13|(10+R(6))<<7|((R(32)<<2)&0x7c)|R(2)<<12);else h(2|6<<13|R(64)<<7|rs()<<2);break;}
     case 19:{u32 r=2+R(6);h(1|4<<13|R(3)<<10|r<<7|(1+R(31))<<2);break;}
     case 20:{u32 k=R(4);u32 b=R(4)<<5; h(0|4<<13|k<<10|(k==3?b&0x20:b)|0<<7|(2+R(6))<<2);break;} // Zcb memory
     case 21:{static const u32 z[]={0,1,2,3,5};u32 r=2+R(6); if(R(3)==0)h(1|4<<13|1<<12|3<<10|r<<7|2<<5|R(8)<<2);else if(R(4)) h(1|4<<13|1<<12|3<<10|r<<7|3<<5|z[R(5)]<<2);else w(rs()<<20|rs()<<15|rd()<<7|0x0b);break;} } }
  // Codes next to defined ones: ECALL, EBREAK, xRET, WFI, SFENCE.VMA with rd or rs1 not zero, and MISC-MEM with any funct3 and any fields.
  void undef(){ static const u32 f12[]={0,1,0x302,0x102,0x105,0x120}; u32 d=R(2)?R(32):0,a=R(2)?R(32):0; if(!d&&!a)a=1+R(31);
    if(R(3))w(f12[R(6)]<<20|a<<15|d<<7|0x73);else w(I(R(4096),a,R(8),d,0x0f)); }
  void priv_down(){ // run a few instructions in U or S, then ecall (the M handler returns to M)
    li(27,R(2)?0x800:0); w(I(-1,0,0,3,0x13)); li(4,0x1800); w(C(0x300,4,3,0)); w(C(0x300,27,2,0)); u32 a=pc;w(0x17|3<<7);w(I(20,3,0,3,0x13));w(C(0x341,3,1,0));w(0x30200073);while(pc<a+20)w(0x13); }
  void block(){ u32 k=R(38);
    if(k<17){simple();return;}
    if(k<21){ u32 at=pc; bool c=R(3)==0; if(c)h(0);else w(0); u32 n=R(6);for(u32 i=0;i<n;i++)simple(); s32 o=pc-at;
      u32 save=pc;pc=at; static const u32 f[]={0,1,4,5,6,7}; if(c){u32 u=o;h(1|(6+R(2))<<13|((u>>8)&1)<<12|((u>>3)&3)<<10|(2+R(6))<<7|((u>>6)&3)<<5|((u>>1)&3)<<3|((u>>5)&1)<<2);}else w(Bt(o,rs(),rs(),f[R(6)])); pc=save; return;}
    if(k<23){ w(I(1+R(9),0,0,4,0x13)); if(R(2))h(1); u32 top=pc;u32 n=1+R(6);for(u32 i=0;i<n;i++)simple(); w(I(-1,4,0,4,0x13)); w(Bt((s32)top-(s32)pc,4,0,1)); return;}
    if(k<25){ u32 a=pc;w(0);u32 b=pc;w(0);u32 f=pc;u32 n=R(4);for(u32 i=0;i<n;i++)simple(); if(R(2))h(0x8082);else w(0x00008067); u32 e=pc;pc=a;w(Jt(f-a,1));pc=b;w(Jt(e-b,0));pc=e;return;}
    if(k==25){ u32 a=pc;w(0x17|3<<7);w(0);u32 n=R(3);for(u32 i=0;i<n;i++)simple();u32 s=pc;pc=a+4;w(I(s-a,3,0,R(2)?1:0,0x67));pc=s;return;}
    if(k==26||k==27){ static const u32 c[]={0x340,0x343,0x342,0xB02,0xB82,0xF14,0x140,0x142,0x143,0x100,0x104,0x141,0x180,0x301,0x7C0,0x341,0x300,0x300,0x306,0x106,0xC02,0xC82}; u32 a=c[R(22)],f=1+R(3)+4*R(2); if((F&F_NOINST)&&(a&0xf7f)==0xB02)a=0x340; if(a==0x7C0&&!(F&F_NOCSR))a=0x340; bool ro=(a>>10)==3&&R(3); if(ro||a==0x300||a==0x100||a==0x104||a==0x301||a==0x7C0)w(C(a,0,2,rd()));else w(C(a,rs(),f,rd()));return;}
    if(k==28&&R(2)){ undef();return; }
    if(k==28){ static const u32 t[]={0x73,0x100073,0xffffffff,0,0x0000100f,0x0ff0000f,0x10500073,0x12000073,0x10200073}; u32 v=t[R(9)]; if(v==0x10500073&&!(F&F_WFI))v=0x13; if(v==0x10200073){ if(!(F&F_PRIV))v=0x13; else {w(0x13);return;} } w(v);return;}
    if(k==29&&(F&F_SMC)){ if(pc&2)h(1); u32 a=pc; w(0x17|3<<7); u32 ni=I(R(2048),5+R(14),0,rd(),0x13); li(4,ni); u32 s=pc; w(0); w(0x100f); u32 t=pc; w(R(2)?Bt(8,0,0,0):I(1,5,0,5,0x13)); w(I(1,6,0,6,0x13)); u32 e=pc; pc=s; w(Sw(t-a,4,3,2)); pc=e; return;}
    if(k==30){ w(0x30046073); return; } // csrsi mstatus,8
    if(k<34&&(F&F_PRIV)){ priv_down(); if((F&F_WFI)&&R(4)==0)w(0x10500073); u32 n=1+R(10); for(u32 i=0;i<n;i++){ if(R(8)==0)w(R(3)?C(0x340+R(4),rs(),2,rd()):(F&F_WFI)&&R(3)==0?0x10500073:R(2)?0x30200073:0x12000073);else if(R(8)==0)w(C(0x140+R(4),rs(),1+R(3),rd()));else if(R(10)==0)w(C(R(2)?0xC02:0xC82,0,2,rd()));else if(R(12)==0)undef();else simple();} w(0x73); return;}
    if(k==34&&(F&F_PMP)){ u32 i=R(7); u32 A=(F&F_NAPOT)?R(4):R(3); u32 a; bool code=(F&F_PMPX)&&R(3)==0; u32 base=code?R(0x3000):0x30000+R(0x180); if(A==3)a=(base>>2&~((1u<<R(5))-1))|((1u<<R(4))-1);else a=base>>2; li(27,a); w(C(0x3B0+i,27,1,rd())); bool lk=R(12)==0&&!code&&i>=4; u32 cf=(lk?0x80:0)|A<<3|R(8); u32 sh=8*(i&3); li(27,0xffu<<sh); w(C(0x3A0+(i>>2),27,3,0)); li(27,cf<<sh); w(C(0x3A0+(i>>2),27,2,rd())); return;}
    if(k==35&&(F&F_PRIV)){ li(27,g()&0xB0FFu&~0x0000u); w(C(0x302,27,1,rd())); li(27,g()&0x222); w(C(0x303,27,1,rd())); li(27,0x700000); w(C(0x300,27,3,0)); li(27,(g()&7)<<20); if(R(2))w(C(0x300,27,2,rd())); w(C(0x100,2,6+R(2),0)); return;}
    if(k==36&&(F&F_MPRV)){ li(27,0x21800); w(C(0x300,27,3,0)); li(27,0x20000|(R(2)?0x800:0)); w(C(0x300,27,2,0)); u32 n=1+R(4);for(u32 i=0;i<n;i++)simple(); li(27,0x20000); w(C(0x300,27,3,0)); return;}
    simple(); } };
int main(int argc,char**argv){ int s0=atoi(argv[1]),cnt=atoi(argv[2]); int N=atoi(argv[3]); F=strtoul(argv[4],0,0); int stuck=0; u64 tot=0,cyc=0,traps=0,irqs=0,clics=0,low=0; VerilatedContext ctx;
 for(int s=s0;s<s0+cnt;s++){ static ISS iss; new(&iss) ISS(); memset(iss.m,0,MEMB); Gen g(s,iss.m); typedef Gen G;
  // common handler body: X = 0x300 (M) or 0x100 (S). Skips the faulting instruction unless interrupt; ecall in M handler: return to M.
  auto handler=[&](u32 at,u32 X){ bool M=X==0x300; u32 ep=X+0x41,ca=X+0x42; g.pc=at; g.w(G::I(-16,2,0,2,0x13)); g.w(G::Sw(0,5,2,2)); g.w(G::Sw(4,6,2,2)); g.w(G::C(ca,0,2,5)); u32 b1=g.pc; g.w(0);
    if(M){ g.w(G::I(-8,5,0,5,0x13)); g.w(G::I(4,5,3,5,0x13)); u32 b2=g.pc; g.w(0); g.li(6,0x1800); g.w(G::C(0x300,6,2,0)); u32 e=g.pc; g.pc=b2; g.w(G::Bt(e-b2,5,0,0)); g.pc=e; }
    if(M){ g.w(G::C(ep,0,2,6)); g.w(G::I(0,6,5,5,3)); g.w(G::I(3,5,7,5,0x13)); g.w(G::I(2,6,0,6,0x13)); g.w(G::I(-3,5,0,5,0x13)); g.w(G::Bt(8,5,0,1)); g.w(G::I(2,6,0,6,0x13)); g.w(G::C(ep,6,1,0)); }
    else g.w(G::C(0x141,2,6,0)); // S: sepc |= 2 : lands inside/after, any deterministic behaviour is fine
    u32 e=g.pc; g.pc=b1; g.w(G::Bt(e-b1,5,0,4)); g.pc=e; g.w(G::I(0,2,2,5,3)); g.w(G::I(4,2,2,6,3)); g.w(G::I(16,2,0,2,0x13)); g.w(M?0x30200073:0x10200073); };
  handler(0x1C000,0x300); handler(0x1D000,0x100);
  // CLIC handler: records mcause, returns
  g.pc=0x1E000; g.w(G::I(-16,2,0,2,0x13)); g.w(G::Sw(0,5,2,2)); g.w(G::C(0x342,0,2,5)); g.w(G::I(0,2,2,5,3)); g.w(G::I(16,2,0,2,0x13)); g.w(0x30200073);
  for(int i=0;i<16;i++){ g.pc=0x1C100+4*i; g.w(i?G::Jt(-0x100-4*i,0):G::Jt(-0x100,0)); g.pc=0x1D100+4*i; g.w(G::Jt(-0x100-4*i,0)); g.pc=0x1F000+4*i; g.w(0x1E000); }
  g.pc=0; for(int r=1;r<32;r++) g.li(r,r==2?0x3F000:r==8?0x30000+4*g.R(64):r==9?0x30000+g.R(200):g.R(3)?g.g():g.R(8)-4);
  g.li(5,s&1?0x1C101:0x1C000); g.w(0x30529073); g.li(5,s&2?0x1D101:0x1D000); g.w(G::C(0x105,5,1,0)); g.li(5,0x1F000); g.w(G::C(0x307,5,1,0)); g.li(5,0xAAA); g.w(0x30429073);
  g.li(5,0x3fffffff); if(!(F&F_NAPOT)){ g.w(G::C(0x3B7,5,1,0)); g.li(5,0x0F000000);} else {g.w(G::C(0x3B7,5,1,0)); g.li(5,0x1F000000);} g.w(G::C(0x3A1,5,1,0));
  u32 loop=g.pc; while(g.pc<(u32)(3000+g.R(9000)))g.block(); g.w(G::Jt((s32)loop-(s32)g.pc,0)); for(u32 a=0x30000;a<0x30200;a++)iss.m[a]=g.g();
  Vdut t{&ctx}; auto*rt=t.rootp; for(u32 a=0;a<MEMB;a+=4)rt->dut__DOT__mem[a/4]=iss.rw(a);
  std::mt19937 q(s*7+1); std::deque<St> ds; t.rst=1;t.mtip=t.msip=t.seip=0;t.clic_irq=0;t.clic_id=0;t.clic_level=0;t.rdy=1; int n=0,idle=0,tnr=0; u32 lh[3]={0,0,0}; int hold[3]={0,0,0}; int rec[32]; memset(rec,0,sizeof rec); int cl=0,cid=0,clv=0,crec=0,ccid=0,cclv=0;
  u32 hp[16]={0},hi[16]={0}; int hn=0;
  for(u64 c=0;n<N;c++){ t.clk=1;t.eval(); bool claimed=false; t.clk=0; if(c==4)t.rst=0;
   if(F&F_WAIT)t.rdy=(q()%4)!=0;
   if((F&F_IRQ)&&c>400){ for(int k=0;k<3;k++){ if(hold[k])hold[k]--; else if(q()%300==0||(idle>60&&q()%10==0))hold[k]=1+q()%80; } t.mtip=hold[0]>0;t.msip=hold[1]>0;t.seip=hold[2]>0; }
   if((F&F_CLIC)&&c>400){ if(!cl&&q()%250==0){cl=1;cid=1+q()%7;clv=1+q()%255;} t.clic_irq=cl&&clv>t.mil&&((F&F_OLDWFI)?iss.clic_ok(clv):true); t.clic_id=cid;t.clic_level=clv; }
   t.eval(); lh[2]=lh[1];lh[1]=lh[0];lh[0]=(t.mtip<<7)|(t.msip<<3)|(t.seip<<9); if(t.claim)claimed=true; if(c<5)continue; cyc++;
   if(t.mtip)rec[7]=60;else if(rec[7])rec[7]--; if(t.msip)rec[3]=60;else if(rec[3])rec[3]--; if(t.seip)rec[9]=60;else if(rec[9])rec[9]--;
   if(t.wv){u32 k=0;for(int i=0;i<4;i++)if(t.wb>>i&1)k|=255u<<(8*i);ds.push_back({t.wa,t.wd&k,k});}
   if(t.tev&&++tnr>300){ stuck++; printf("  seed %d: ended at retire %d, trap loop with core and model in agreement (pc=%08x cause=%08x)\n",s,n,t.tpc,t.tca); break; }
   if(t.tev){ idle=0; bool in=t.tca>>31; u32 k=t.tca&31; const char*w=0; u32 p=iss.pc;
     if(in){ if(!iss.irq_ok(k)||!rec[k])w="interrupt not allowed"; else if(p!=t.tpc)w="interrupt at the wrong instruction"; else if(iss.best(lh[2])!=k)w="not the highest-priority interrupt"; else{ iss.irq(k);irqs++; } }
     else { hp[hn&15]=p;hi[hn&15]=iss.rw(p);hn++; int pr0=iss.pr; iss.step(); if(pr0<3)low++; traps++; u32 ca=iss.pr==1?iss.scause:iss.mcause,tv=iss.pr==1?iss.stval:iss.mtval; if(p!=t.tpc||!iss.trapped)w="unexpected trap"; else if(ca!=t.tca||tv!=t.ttv)w="wrong cause or tval"; }
     if(w){printf("MISMATCH(%s) seed %d retire %d: dut trap pc=%08x cause=%08x tval=%08x | iss pc=%08x raw=%08x pr=%d mcause=%08x mtval=%08x\n",w,s,n,t.tpc,t.tca,t.ttv,p,iss.rw(p),iss.pr,iss.mcause,iss.mtval); for(int k=10;k>0;k--)printf("   pc=%08x raw=%08x\n",hp[(hn-k)&15],hi[(hn-k)&15]); return 1;} }
   if(claimed){crec=1;cl=0;ccid=cid;cclv=clv;}
   if(t.rv){ idle=0; tnr=0; bool bad=false; const char*why="";
     for(int guard=0;;guard++){ if(guard>40){bad=true;why="no path";break;}
       if(t.rpc==0x1E000&&iss.pc!=0x1E000&&crec){ if(!iss.clic_ok(cclv)){bad=true;why="clic not allowed";break;} iss.clic(ccid,cclv);crec=0;clics++; continue; }
       hp[hn&15]=iss.pc;hi[hn&15]=iss.rw(iss.pc);hn++; int pr0=iss.pr; u32 p=iss.pc; iss.step(); if(pr0<3)low++;
       if(iss.trapped){bad=true;why="retired an instruction that must trap";break;}
       if(iss.trapped){traps++; if(p==t.rpc&&iss.pc!=t.rpc){bad=true;why="retired an instruction that must trap";break;} continue;}
       if(p!=t.rpc||(bool)t.rwe!=iss.we||(iss.we&&(t.rrd!=iss.rd||t.rval!=iss.val))){bad=true;why="retire";}
       n++;tot++; { static int lv; if(n<3)lv=0; bool pend=(t.mtip&&iss.irq_ok(7))||(t.msip&&iss.irq_ok(3))||(t.seip&&iss.irq_ok(9)); lv=pend?lv+1:0; if(lv>16){bad=true;why="pending interrupt not taken";} } if(bad)printf("  iss pc=%08x we=%d x%d=%08x pr=%d A=%08x B=%08x\n",p,iss.we,iss.rd,iss.val,pr0,iss.oa,iss.ob); break; }
     while(!iss.st.empty()&&!bad){ if(ds.empty()){bad=true;why="store missing";break;} St a=ds.front(),b=iss.st.front(); ds.pop_front();iss.st.pop_front(); if(a.a!=b.a||a.d!=b.d||a.m!=b.m){printf("store dut %x=%x/%x iss %x=%x/%x\n",a.a,a.d,a.m,b.a,b.d,b.m);bad=true;why="store";} }
     if(bad){printf("MISMATCH(%s) seed %d retire %d: dut pc=%08x we=%d x%d=%08x mcause=%08x scause=%08x | iss pc=%08x pr=%d mst=%08x mcause=%08x mtval=%08x\n",why,s,n,t.rpc,t.rwe,t.rrd,t.rval,t.mcause,t.scause,iss.pc,iss.pr,iss.mst,iss.mcause,iss.mtval); for(int k=10;k>0;k--)printf("   pc=%08x raw=%08x\n",hp[(hn-k)&15],hi[(hn-k)&15]); return 1;} }
   else if(++idle>3000){printf("HANG seed %d retire %d iss.pc=%08x raw=%08x halted=%d\n",s,n,iss.pc,iss.rw(iss.pc),t.halted);return 1;} } }
 printf("OK seeds %d..%d: %llu instructions matched (%llu in S/U), %llu cycles, %llu traps, %llu interrupts, %llu CLIC\n",s0,s0+cnt-1,(unsigned long long)tot,(unsigned long long)low,(unsigned long long)cyc,(unsigned long long)traps,(unsigned long long)irqs,(unsigned long long)clics); }
