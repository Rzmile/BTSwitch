#define main BTSwitchAppMain
#import "BTSwitch.m"
#undef main
#include <assert.h>
int main(void){@autoreleasepool{
    [NSApplication sharedApplication];
    Agent *a=[Agent new]; NSMenu *m=[NSMenu new];
    [a addRates:m];NSMenu *choices=a.rateRoot.submenu;
    assert(choices.numberOfItems==5 && selectedHz()==167);
    for(int n=0;n<5;n++){
        NSMenuItem *item=[choices itemAtIndex:n];NSInteger hz=rateChoices()[n].integerValue;
        assert(item.tag==hz && item.target==a && item.action==@selector(chooseRate:));
        [a chooseRate:item];
        assert([a.rateRoot.title containsString:rateName(hz)] && selectedHz()==hz);
        int selected=0;
        for(NSMenuItem *e in choices.itemArray)selected+=e.state==NSControlStateValueOn;
        assert(selected==1 && item.state==NSControlStateValueOn);
        Agent *next=[Agent new];[next addRates:[NSMenu new]];
        assert([next.rateRoot.submenu itemAtIndex:n].state==NSControlStateValueOn);
    }
    [NSUserDefaults.standardUserDefaults removeObjectForKey:rateKey];
    puts("PASS five rates, menu labels, selection, restore and default");
}return 0;}
