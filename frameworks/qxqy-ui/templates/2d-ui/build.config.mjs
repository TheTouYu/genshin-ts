// Three native UI templates. No external image IDs, remote sprites or game save paths.
export default {
  projectName:'lantern',
  moduleDirs:['lua/game','lua/ui'],
  server:{hostId:'n1',removeIds:Array.from({length:10},(_,i)=>'n'+(i+2))},
  templates:[
    {kind:'image',name:'cell'},
    {kind:'cursor',name:'hit'},
    {kind:'textbox',name:'stext',props:{posX:0,posY:0,width:760,height:48,fontSize:24,
      text:'',fontColor:'#FFFFFFFF',horizontalAlignment:'Middle',verticalAlignment:'Middle'}},
  ],
  guidPlaceholders:{__GUID_CELL__:'cell',__GUID_TEXT__:'stext',__GUID_HIT__:'hit'},
}
