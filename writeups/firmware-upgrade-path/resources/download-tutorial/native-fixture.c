/* SYNTHETIC configuration/RI/key fixture. No real device identity or secrets. */
#include <string.h>
int cfg_GetParamValueByUri(const char *uri,char *out){
 const char *s=NULL;
 if(strstr(uri,"Polling_URL"))s="https://swupd.wifi.nokia.com";
 else if(strstr(uri,"Client_Auth_Key"))s="SYNTHETIC_OTA_KEY";
 else if(strstr(uri,"OperatorUniqueID"))s="";
 else if(strstr(uri,"ModelName"))s="Synthetic Beacon";
 else if(strstr(uri,"SoftwareVersion"))s="SYNTHETIC_BUILD";
 else if(strstr(uri,"MACAddress"))s="00:00:00:00:00:01";
 else if(strstr(uri,"SerialNumber"))s="SYNTHETIC_SERIAL";
 else if(strstr(uri,"WlanRegionWithHighPriority"))s="false";
 else if(strstr(uri,"WlanRegion"))s="qa";
 if(!s)return 1;strcpy(out,s);return 0;
}
int scfg_get(const char *name,char *out,int n){const char *s=!strcmp(name,"OperatorID")?"TEST":"eu";if((int)strlen(s)>=n)return 1;strcpy(out,s);return 0;}
int SE_getKeyByName(const char *name,char **out){*out="SYNTHETIC_FIRMWARE_KEY";return strcmp(name,"key18");}
