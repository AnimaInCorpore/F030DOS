// Selected sub_00049DD7 path with no external button/position/draw callbacks.
// driver is the captured six-byte DOS driver memory seam, not a target driver.
export function sub_00049DD7_bounded(state,driver) {
 const v=new DataView(state.buffer,state.byteOffset,state.byteLength);
 const u=o=>v.getUint32(o,true), put=(o,x)=>v.setUint32(o,x>>>0,true), signed=o=>v.getInt32(o,true);
 put(0x21ba,u(0x21ba)+1);
 if(signed(0xf04c)>0)return;
 put(0xf04c,u(0xf04c)+1);
 for(const [to,from] of [[0xf058,0xf044],[0xf094,0xf08c],[0xf080,0xf048]])put(to,u(from));
 for(const [offset,mask] of [[0xf044,1],[0xf08c,2],[0xf048,4]])put(offset,driver[0]&mask?1:0);
 const buttonChanged=u(0xf044)!==u(0xf058)||u(0xf08c)!==u(0xf094)||u(0xf048)!==u(0xf080);
 if(buttonChanged&&u(0xeff0)!==0)throw new Error('Unproven: button callback');
 if(signed(0xf088)>0){put(0xf04c,u(0xf04c)-1);return;}
 put(0xf07c,u(0xf05c));put(0xf078,u(0xf060));
 const input=new DataView(driver.buffer,driver.byteOffset,driver.byteLength);
 put(0xf05c,input.getInt16(2,true)>>3);put(0xf060,input.getInt16(4,true)>>3);
 const moved=u(0xf05c)!==u(0xf07c)||u(0xf060)!==u(0xf078);
 if(moved&&(u(0xf000)!==0||signed(0xeff4)>=0))throw new Error('Unproven: movement callback or draw');
 put(0xf04c,u(0xf04c)-1);
}
