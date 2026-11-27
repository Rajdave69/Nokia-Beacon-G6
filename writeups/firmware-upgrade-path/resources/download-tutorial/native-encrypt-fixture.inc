/* Added only to a temporary test build, never the operational helper. */
static int fixture_count(const char *s){int n=0;while(*s){if(*s<'0'||*s>'9')return -1;n=n*10+*s++-'0';}return n;}
static int fixture(const char *key_path,const char *dest,int count){
 FILE *f=fopen(key_path,"rb");char key[4096];if(!f)return 1;int kn=fread(key,1,sizeof(key),f);fclose(f);
 void *se=dlopen("libsec_engine.so",RTLD_NOW|RTLD_GLOBAL);
 int (*crypt)(int,void*,int,char*,int,void**,int*)=se?dlsym(se,"SE_encBin2BinNopad"):NULL;
 void (*release)(void*)=se?dlsym(se,"SE_bufFree"):NULL;
 if(!crypt||!release)return 1;f=create(dest);if(!f)return 1;
 unsigned char block[1024];size_t total=count,padded=(total/16+1)*16,pos=0;
 while(pos<padded){size_t n=padded-pos>1024?1024:padded-pos;
  for(size_t i=0;i<n;i++)block[i]=pos+i<total?(unsigned char)((pos+i)%251):(unsigned char)(padded-total);
  void *out=NULL;int on=0;int status=crypt(1,block,n,key,kn,&out,&on);if(status||on!=(int)n){fprintf(stderr,"synthetic encrypt status=%d output=%d input=%zu\n",status,on,n);return 1;}
  if(fwrite(out,1,on,f)!=(size_t)on)return 1;release(out);pos+=n;
 }return fclose(f)?1:0;
}
