// Initial brush positions in the supplied Columbina portrait, 1024 x 1536.
// Keep these in source orientation. The right-hand stage mirrors the finished layers.
export default function right({group,e,r,t,line,star}) {
  const ink='251c37', midnight='342540', plum='49365d', wave='604674', lilac='9374a3'
  const pink='cf538c', rose='ef83b6', pearl='f9f4ff', silk='ece1f8', veil='fffaff', snow='ffffff'
  const fold='cdbce3', shade='aa93bf', rim='74608d', blush='ffd8e7'
  const face='ffe5e2', skin='ffe1dd', shadow='e1aeb1', lip='9f5051'
  const cream='fff0e6', gold='d8bcae', bronze='967381', bow='403058', satin='594482'
  const deg=180/Math.PI
  const pen=(x,y,u,v,w,c)=>e((x+u)/2,(y+v)/2,Math.hypot(u-x,v-y),w,c,Math.atan2(v-y,u-x)*deg)
  const tip=(x,y,u,v,w,c)=>t((x+u)/2,(y+v)/2,w,Math.hypot(u-x,v-y),c,Math.atan2(x-u,v-y)*deg)
  const oval=(x,y,w,h,a,c,b=ink,d=2.4)=>{e(x,y,w+d*2,h+d*2,b,a);e(x,y,w,h,c,a)}
  const taper=(x,y,u,v,w,c)=>{pen(x,y,u,v,w,c);tip(x,y,(x+u)/2,(y+v)/2,w,c)}
  const gem=(x,y,w,h,c)=>{tip(x,y-h/2,x,y+.3,w,c);tip(x,y+h/2,x,y-.3,w,c)}

  group('tailR')
  // Hair behind the collar. The outer locks travel in long, alternating curves.
  e(419,482,502,751,midnight,8)
  e(327,591,292,499,ink,27)
  e(223,766,160,311,midnight,28)
  e(584,593,431,1001,ink,-26)
  e(683,906,463,1311,midnight,-21)
  e(845,1287,370,902,ink,-26)
  e(877,1052,207,433,plum,-20)
  pen(687,739,1017,1138,117,wave)
  pen(877,1064,1059,1545,124,plum)
  pen(798,862,952,1134,65,midnight)
  pen(964,1011,943,1199,44,wave)
  pen(864,1014,942,1283,36,midnight)
  pen(858,1205,1046,1419,74,plum)
  pen(856,1254,1049,1421,12,lilac)
  e(808,943,112,427,'583660',-17)
  pen(914,975,878,1110,31,'9c3b76')
  pen(873,1087,915,1217,21,pink)
  e(991,1275,32,224,pink,-51)
  pen(571,212,882,827,164,plum)
  pen(817,547,897,720,51,wave)
  pen(821,538,899,675,18,rose)
  pen(898,634,863,721,17,pink)
  e(712,648,170,412,midnight,-16)
  pen(652,505,671,793,24,wave)
  pen(668,604,740,729,26,pink)
  pen(683,692,949,853,22,rose)
  pen(919,829,940,931,13,pink)
  pen(695,743,941,923,57,ink)
  pen(674,763,935,916,35,wave)
  pen(717,807,934,901,9,lilac)
  pen(285,335,149,828,83,plum)
  pen(292,426,213,718,38,ink)
  pen(264,578,98,875,25,wave)
  pen(209,689,92,801,7,lilac)

  group('bodyR')
  // Foundation, trains and reflected light down the front panels.
  tip(466,464,451,1577,913,shade)
  e(500,1295,558,965,silk,-6)
  e(460,1355,532,779,fold,9)
  e(286,1363,311,780,shade,16)
  tip(371,993,208,1574,399,fold)
  tip(302,1168,105,1544,185,pearl)
  e(174,1253,208,572,shade,24)
  e(103,1260,134,264,fold,27)
  pen(128,1146,6,1413,44,pearl)
  pen(137,1221,37,1350,75,silk)
  pen(115,1232,26,1381,21,blush)
  tip(256,1203,182,1561,115,silk)
  pen(377,1148,250,1543,67,pearl)
  pen(404,1355,290,1539,24,pearl)
  tip(387,1134,445,1556,263,silk)
  tip(463,1107,412,1552,67,fold)
  tip(493,996,525,1575,139,pearl)
  tip(602,815,619,1586,201,fold)
  tip(559,1055,556,1556,72,pearl)
  tip(638,1041,708,1558,120,silk)
  tip(643,1141,717,1553,38,pearl)
  tip(675,1187,826,1541,97,silk)
  tip(700,1300,779,1514,22,cream)
  // The pale gold crescent work on the skirt.
  for(const sign of [-1,1]){
    const x=607+sign*27
    pen(x+6*sign,1110,x-4*sign,1277,19,cream)
    line(610,1366,609+sign*35,1411,16,cream)
    line(609+sign*34,1410,609+sign*103,1470,20,cream)
    pen(615,1433,612+sign*26,1398,13,cream)
    pen(610,1460,623+sign*27,1419,12,cream)
    pen(611,1470,613+sign*76,1523,9,pearl)
  }
  star(606,1296,109,100,bronze)
  star(606,1296,105,96,cream)
  star(606,1296,76,74,'f3cbe7')
  star(608,1293,57,63,pearl)
  for(const [x,y,w,h] of [[599,1136,42,69],[615,1352,23,40],[497,1226,20,52]]){
    gem(x,y,w,h,cream)
    gem(x,y,w*.5,h*.61,fold)
  }
  pen(411,1318,305,1416,34,cream)
  pen(438,1316,505,1475,28,cream)
  line(433,1332,384,1548,13,cream)
  pen(451,1353,516,1505,10,cream)
  // Far folds turn back near the hem and expose a thin rose underside.
  e(757,1213,180,535,shade,-25)
  e(763,1163,109,574,fold,-24)
  tip(728,1189,845,1473,72,shade)
  pen(882,1321,815,1419,77,fold)
  tip(943,1503,783,1386,67,silk)
  pen(805,1379,923,1480,18,blush)
  e(747,1087,127,307,silk,-32)
  tip(845,1289,713,1051,92,pearl)
  pen(684,1116,750,1219,23,fold)
  pen(702,1186,847,1290,21,blush)
  tip(856,1144,718,940,89,silk)
  pen(733,913,860,1148,30,pearl)
  tip(763,1133,661,959,84,pearl)
  pen(665,1033,756,1133,23,blush)
  // The nearer shoulder and arm under the cape.
  oval(304,821,208,294,0,skin,lip)
  pen(256,676,194,794,13,veil)
  pen(364,709,396,827,46,shadow)
  e(314,913,252,238,fold,13)
  oval(232,1165,129,333,11,skin,lip)
  e(251,1116,119,316,skin,19)
  pen(239,1085,164,1254,13,shadow)
  e(410,948,224,428,fold,19)
  e(444,921,132,382,silk,22)
  e(384,1024,87,352,silk,17)
  tip(341,1361,432,941,110,shade)
  pen(426,1085,351,1219,16,'ebaec9')
  pen(349,1104,334,1240,52,pearl)
  tip(283,1388,461,1086,110,silk)
  pen(285,1383,436,1260,20,blush)
  tip(433,1265,449,1098,59,fold)
  e(467,990,81,246,silk,18)
  pen(507,985,423,1123,27,blush)
  // Lavender light on the overlapping feathers.
  for(const [x,y,u,v,w] of [
    [349,1149,453,908,71],[408,1075,469,881,54],[311,1017,442,876,57],
    [382,977,459,870,46],[426,986,479,857,58],[466,947,489,833,45],
    [866,1149,742,983,47],[779,1045,667,916,53],[827,1036,706,965,41],
    [735,1045,646,895,44],[695,1016,647,904,39],[677,978,637,829,45]
  ]){
    tip(x,y,u,v,w+9,shade)
    taper(x,y,u,v,w,pearl)
  }
  // Outside of the upper sleeve, two levels of ruffles.
  tip(3,1116,222,912,198,fold)
  e(142,1015,178,282,fold,43)
  e(106,1084,123,219,silk,38)
  e(146,1047,94,254,pearl,38)
  tip(75,1216,226,1004,79,pearl)
  pen(65,1229,218,1071,17,blush)
  tip(3,1117,215,966,119,pearl)
  pen(11,1115,110,1061,17,blush)
  pen(101,1072,215,991,21,blush)
  pen(192,1020,265,967,31,blush)
  tip(17,1013,245,881,103,fold)
  tip(40,964,202,872,84,silk)
  pen(49,965,224,853,27,veil)
  tip(135,958,237,843,85,pearl)
  tip(172,1102,265,1015,30,pearl)
  oval(225,840,160,76,41,silk,gold,10)
  // Neck, scalloped collar and ribbons.
  e(476,566,168,253,shadow,2)
  tip(533,739,485,507,201,shadow)
  e(502,622,100,174,'f4cdce',-14)
  tip(547,689,526,589,52,skin)
  for(const [x,y,w,h,a] of [[406,649,76,94,-9],[464,664,77,115,-29],[511,678,69,94,-16],[559,685,36,81,23]]){
    oval(x,y,w,h,a,fold,rim)
    pen(x-w*.2,y-h*.5,x+w*.42,y-h*.29,9,pearl)
  }
  pen(253,659,512,761,31,fold)
  pen(256,668,425,746,26,silk)
  e(409,750,88,144,fold,-44)
  e(418,734,52,182,silk,-42)
  pen(358,673,536,730,38,bow)
  pen(369,658,510,703,10,gold)
  tip(502,1189,543,965,88,bow)
  tip(691,1228,636,962,53,bow)
  tip(542,731,534,1000,79,bow)
  tip(518,753,624,986,92,bow)
  pen(538,762,550,1043,38,satin)
  pen(540,777,662,1001,34,satin)
  tip(574,1066,536,973,70,bow)
  tip(628,1066,632,953,74,bow)
  oval(605,811,142,65,46,bow)
  oval(481,793,123,64,-34,bow)
  pen(571,754,659,813,23,satin)
  pen(480,752,425,828,20,satin)
  // The bell-shaped pendant and moonstone.
  gem(574,891,49,86,gold)
  gem(574,891,38,66,pearl)
  for(const [x,y] of [[555,785],[562,826]]) r(x,y,22,22,cream,40)
  oval(535,736,69,64,-19,cream,bronze)
  e(542,736,60,58,bow)
  oval(549,738,52,65,-31,cream,gold)
  oval(552,737,39,49,-29,'969de9',rim)
  e(556,748,35,22,'b8edff',-32)
  star(543,724,16,20,snow)
  e(561,740,7,8,veil)
  // The shadow of the crown stays behind the forward strands.
  oval(433,286,457,459,-18,midnight)
  e(431,254,411,379,plum,-15)
  pen(328,78,532,83,19,lilac)
  pen(207,209,351,62,10,lilac)
  e(634,316,182,407,plum,-33)
  e(633,248,169,374,plum,-39)
  pen(744,431,764,615,81,midnight)
  pen(276,470,361,677,35,plum)
  pen(300,474,348,689,13,pink)

  group('headR')
  // The jaw falls along a shallow diagonal, ending in a short flat chin.
  for(const [c,pad] of [[lip,4],[face,0]]){
    e(501,396,307+pad,322+pad,c,-22)
    e(534,424,253+pad,265+pad,c,8)
    e(531,538,175+pad,51+pad,c,4)
    tip(611+pad*.5,550+pad*.5,536,457,191+pad,c)
  }
  e(473,358,231,180,'f8d5d7',-23)
  e(540,460,197,177,face)
  pen(602,550,641,463,36,face)
  e(578,416,19,12,snow,19)
  tip(588,430,581,416,9,snow)
  // The brows are part of the face. They remain when she closes her eyes.
  pen(361,369,447,311,10,'4d2a47')
  pen(550,279,596,268,9,'4d2a47')
  // The two headpieces sweep away from their small flowers.
  for(const [x,y,u,v,w] of [
    [192,122,178,331,42],[142,252,168,382,37],
    [126,293,165,393,34],[284,148,196,314,44],[277,213,196,337,40],
    [264,265,203,360,32],[230,309,187,375,29],[112,560,177,438,39],
    [34,511,171,433,41],[68,463,162,414,27],[165,565,186,439,28],
    [515,5,662,147,46],[536,68,685,181,39],[644,43,719,198,42],
    [476,78,674,171,46],[504,127,671,188,37],
    [871,292,744,265,34],[820,340,733,264,34],[789,346,715,266,31]
  ]) pen(x,y,u,v,w,silk)

  group('lashR')
  // Almond-shaped whites, dark winged lashes and fine lower corners.
  const lash='32192f'
  e(441,395,115,57,'a65a6c',-22)
  e(443,393,112,55,'fff9fc',-22)
  pen(377,415,456,352,19,lash)
  pen(403,380,477,355,15,lash)
  pen(448,358,498,385,9,lash)
  tip(352,417,398,399,23,lash)
  pen(373,395,402,393,8,lash)
  pen(405,361,425,377,7,lash)
  pen(445,348,457,365,6,lash)
  pen(393,419,442,425,4,'754257')
  e(591,334,78,49,'a65a6c',-32)
  e(590,333,77,49,'fff9fc',-32)
  pen(554,352,581,304,12,lash)
  pen(562,321,613,298,15,lash)
  pen(591,300,630,321,18,lash)
  tip(644,304,610,315,16,lash)
  pen(604,289,597,308,8,lash)
  pen(620,298,609,310,7,lash)
  pen(625,318,619,351,6,lash)

  group('lookR')
  // The lower edge of each violet iris catches the light. Move the pupils
  // and reflections together by a few source pixels, inside the whites.
  for(const [x,y,k] of [[450,391,1],[592,333,.84]]){
    e(x,y,60*k,53*k,'381931',-21)
    e(x,y+1,54*k,49*k,'66306f',-21)
    e(x+2,y+7,53*k,38*k,'a661b2',-21)
    e(x+5,y+14,48*k,21*k,'e589c8',-21)
    e(x+6,y+18,32*k,11*k,'ffc3e3',-21)
    e(x,y-6,17*k,29*k,'35183e',-19)
    e(x-2,y-19,51*k,10*k,'381931',-19)
    e(x-3,y-13,13*k,14*k,snow)
    star(x+13*k,y+9,10*k,13*k,'fff8fc')
    e(x-15*k,y+12,5,6,'ffd6fc')
  }

  group('smileR')
  pen(555,481,566,480,3.9,'6d282f')
  pen(561,482,581,473,4.2,lip)
  pen(576,475,593,467,4.3,lip)
  pen(587,469,602,464,4.1,lip)
  pen(599,465,606,461,3.6,'632727')
  e(585,474,31,6,'ffc9cc',-23)
  e(588,473,6,3,snow,-24)

  group('lockR')
  // Keep the centre of the fringe above both irises.
  oval(280,329,126,510,12,midnight)
  oval(339,257,94,338,-8,plum)
  pen(297,121,347,415,20,wave)
  pen(318,208,375,417,15,midnight)
  oval(410,233,124,267,-27,midnight)
  e(393,199,111,226,plum,-22)
  oval(473,223,97,257,-21,midnight)
  oval(487,211,79,252,-27,plum)
  e(449,201,82,217,plum,-29)
  pen(365,84,478,341,35,plum)
  pen(391,183,507,306,16,midnight)
  for(const [x,y,a] of [[316,232,-1],[363,219,-11],[402,208,-20],[445,198,-19],[502,184,-21]]){
    e(x,y,46,33,'64417d',a)
  }
  // A rose curl across the cheek and the two long dark tresses under it.
  pen(307,253,362,474,87,midnight)
  pen(311,158,378,407,35,plum)
  pen(306,362,460,509,68,midnight)
  pen(321,442,503,512,24,plum)
  pen(340,470,486,521,33,'9d3f76')
  pen(352,483,506,505,14,pink)
  pen(402,513,512,525,9,rose)
  pen(294,477,464,682,53,midnight)
  pen(379,554,450,677,11,wave)
  pen(448,621,432,739,24,ink)
  pen(414,675,360,712,31,midnight)
  // Side curls with thin reflected pink edges.
  pen(287,233,266,437,18,'ae487d')
  pen(284,340,233,469,28,pink)
  pen(267,425,157,514,19,pink)
  pen(216,487,145,504,5,rose)
  pen(297,417,262,578,10,'a94273')
  pen(283,527,190,629,9,pink)
  pen(461,99,677,399,74,midnight)
  pen(526,178,663,393,25,plum)
  pen(676,317,652,438,18,pink)
  pen(579,193,715,336,13,pink)
  pen(654,289,800,371,19,pink)
  pen(731,341,852,351,8,rose)
  pen(714,381,710,566,16,lilac)
  pen(716,526,591,616,12,lilac)

  group('flowerR')
  // Two small six-petal flowers bind the feather crests.
  for(const [x,y,offset] of [[180,394,13],[711,239,-16]]){
    for(let i=0;i<6;i++){
      const a=i*60+offset
      e(x+27*Math.sin(a/deg),y-27*Math.cos(a/deg),23,58,silk,a)
    }
    oval(x,y,19,20,0,veil,shade,2)
  }
  pen(704,234,714,241,5,snow)

  group('handR')
  // The lifted hand rests on the cape with fingertips just below the light.
  for(const [c,d] of [[lip,4],[skin,0]]){
    e(304,906,94+d,188+d,c,22)
    e(377,854,207+d,79+d,c,-24)
    pen(342,828,471,760,22+d,c)
    pen(389,811,525,781,20+d,c)
    pen(402,834,551,818,20+d,c)
    pen(395,853,541,854,19+d,c)
  }
  e(357,855,150,61,face,-23)
  pen(272,904,378,818,9,veil)
  for(const [x,y,a] of [[457,769,-25],[511,785,-14],[534,820,1],[527,855,5]]){
    e(x,y,17,7,'ffbfc7',a)
  }
  // Cuff blossoms.
  for(const [x,y,a] of [[213,858,84],[269,817,17]]){
    oval(x,y,49,89,a,cream,bronze,2)
    e(x,y,29,68,fold,a)
  }
  oval(259,865,24,25,0,pearl,rim,2)
  for(const a of [21,64,149,213,266]) e(272+33*Math.sin(a/deg),998-33*Math.cos(a/deg),27,88,silk,a)
  e(273,998,19,20,veil)
}
