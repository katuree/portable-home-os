// fake-rdp.c — persistent loopback listener on 3389 (test rig for homeos state machine)
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <netinet/in.h>
#include <sys/socket.h>
int main(void){
    int s=socket(AF_INET,SOCK_STREAM,0);
    int on=1; setsockopt(s,SOL_SOCKET,SO_REUSEADDR,&on,sizeof(on));
    struct sockaddr_in a={0};
    a.sin_family=AF_INET; a.sin_port=htons(3389);
    a.sin_addr.s_addr=htonl(0x7F000001);
    bind(s,(void*)&a,sizeof(a));
    listen(s,8);
    printf("fake-rdp listening\n"); fflush(stdout);
    for(;;){ int c=accept(s,0,0); if(c<0)continue; printf("RDP_HIT\n"); fflush(stdout); close(c); }
    return 0;
}
