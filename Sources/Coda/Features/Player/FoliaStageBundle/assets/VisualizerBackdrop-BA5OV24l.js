import{n as e,r as t}from"./rolldown-runtime-hePW80VL.js";import{t as n}from"./react-Cvdyeg_0.js";import{F as r,Ft as i,I as a,It as o,J as s,L as c,Lt as l,N as u,P as d,U as f,Y as p,Z as m,a as h,bt as g,ct as _,d as v,g as y,h as b,i as x,n as S,p as C,r as w,s as T,t as E,u as D,vt as O,wt as k,xt as A,yt as ee}from"./panelRows-FOoG6-wD.js";import{a as te,i as ne,n as re,o as ie,r as ae}from"./value-jNKkcUOO.js";import{n as oe,r as se,t as ce,u as le}from"./db-CAkVPA39.js";import{t as ue}from"./react-BsKVG573.js";import{C as de,F as fe,a as pe,g as j,m as me,t as he,v as ge}from"./visualizerModes-BU-n07SB.js";import{c as _e,n as ve}from"./lucide-react-B5LDV5Yw.js";import{a as ye,d as be,f as xe,i as Se,l as Ce,n as we,o as Te,r as Ee,s as De,u as Oe}from"./usePlayerChromeSettingsStore-B2VBoqzW.js";import{a as ke,n as Ae,t as je}from"./storagePrimitives-Btzn46vH.js";import{n as Me,r as Ne,t as M}from"./colorMix-08vn8-lY.js";import{n as Pe}from"./beatEffects-BDFl-Qdb.js";import{i as Fe,n as Ie,r as Le,s as Re,t as ze}from"./lucideIconResolver-BCxZrEoL.js";import{a as Be,i as Ve,r as He}from"./motionSignals-BQDV2LVX.js";import{p as Ue,t as We}from"./beatFxLive-HtIJSWVF.js";import{d as Ge,f as Ke,t as qe,u as Je}from"./stageLayers-B_d57RYF.js";function Ye(...e){let t=!Array.isArray(e[0]),n=t?0:-1,r=e[0+n],i=e[1+n],a=e[2+n],o=e[3+n],s=k(i,a,o);return t?s(r):s}var Xe=new Set,Ze=({timestamp:e})=>{Xe.forEach(t=>t.tick(e))},Qe=class extends O{constructor(e){super(),this.state=`idle`,this.startTime=0,this.currentTime=0,this.started=!1,this.hasNextTarget=!1,this.nextTarget=0,this.stop=()=>{this.state!==`idle`&&(this.teardown(),this.options.onStop?.())},this.options=e,ee(e),this.factory=e.type||A,this.generator=this.factory(e);let{driver:t}=e;t&&(this.driver=t(e=>this.tick(e))),this.startTime=this.now(),this.state=`running`,this.driver?this.driver.start():(Xe.size||ie.update(Ze,!0),Xe.add(this))}setTarget(e,t){this.nextTarget=e,this.nextVelocity=t,this.hasNextTarget=!0}retarget(e,t){let{options:n,generator:r}=this;n.keyframes=e,n.velocity=t,this.startTime=this.now(),this.currentTime=0,r.retarget?r.retarget(e,t):this.generator=this.factory(n)}tick(e){let{options:t,hasNextTarget:n}=this,{delay:r=0,onUpdate:i,onPlay:a}=t,o=Math.round(e-this.startTime)-r,s=this.currentTime=Math.max(0,o),c=this.generator.next(s),l=o<0?t.keyframes[0]:c.value;if(n){this.hasNextTarget=!1;let{keyframes:e}=t;e[0]=l,e[1]=this.nextTarget,this.retarget(e,this.nextVelocity??this.getGeneratorVelocity())}(n||!this.started)&&(this.started=!0,a?.()),this.state===`running`&&(i?.(l),c.done&&o>=0&&!n&&!this.hasNextTarget&&this.state===`running`&&(this.notifyFinished(),this.teardown(),this.state=`finished`,t.onComplete?.()))}getGeneratorVelocity(){return g(this.generator,this.currentTime,this.options.velocity)}now(){return this.driver?this.driver.now():ne.now()}teardown(){this.state=`idle`,this.driver?this.driver.stop():(Xe.delete(this),Xe.size||te(Ze))}};function $e(e,t,n={}){let r=e.get(),i=null,a,o=typeof r==`string`?r.replace(/[\d.-]/g,``):void 0,s=e=>a(o?e+o:e),c=()=>e.events.animationStart?.notify(),l=()=>{i&&=(i.stop(),null),e.animation=void 0};if(e.attach((t,r)=>{a=r;let o=tt(t);if(i?.state===`running`){i.setTarget(o,n.velocity);return}let u=tt(e.get()),d=i?i.getGeneratorVelocity():e.getVelocity();if(l(),u===o)return;let f=i=new Qe({keyframes:[u,o],velocity:d,type:`spring`,restDelta:.001,restSpeed:.01,...n,onUpdate:s,onPlay:c});e.animation=f,f.then(()=>{i===f&&(i=null,e.animation=void 0,e.events.animationComplete?.notify())})},l),_(t)){let r=n.skipInitialAnimation===!0,i=t.on(`change`,t=>{r?(r=!1,e.jump(et(t,o),!1)):e.set(et(t,o))}),a=e.on(`destroy`,i);return()=>{i(),a()}}return l}function et(e,t){return t?e+t:e}function tt(e){return typeof e==`number`?e:parseFloat(e)}var N=t(n(),1);function nt(e){let t=o(()=>ae(e)),{isStatic:n}=(0,N.useContext)(m);if(n){let[,n]=(0,N.useState)(e);(0,N.useEffect)(()=>t.on(`change`,n),[])}return t}function rt(e,t){let n=nt(t()),r=()=>n.set(t());return r(),i(()=>{let t=()=>ie.preRender(r,!1,!0),n=e.map(e=>e.on(`change`,t));return()=>{n.forEach(e=>e()),te(r)}}),n}function it(e){re.current=[],e();let t=rt(re.current,e);return re.current=void 0,t}function at(e,t,n,r){if(typeof e==`function`)return it(e);if(n!==void 0&&!Array.isArray(n)&&typeof t!=`function`)return st(e,t,n,r);let i=typeof t==`function`?t:Ye(t,n,r),a=Array.isArray(e)?ot(e,i):ot([e],([e])=>i(e)),o=Array.isArray(e)?void 0:e.accelerate;return o&&!o.isTransformed&&typeof t!=`function`&&Array.isArray(n)&&r?.clamp!==!1&&(a.accelerate={...o,times:t,keyframes:n,isTransformed:!0,...r?.ease?{ease:r.ease}:{}}),a}function ot(e,t){let n=o(()=>[]);return rt(e,()=>{n.length=0;let r=e.length;for(let t=0;t<r;t++)n[t]=e[t].get();return t(n)})}function st(e,t,n,r){let i=o(()=>Object.keys(n)),a=o(()=>({}));for(let o of i)a[o]=at(e,t,n[o],r);return a}function ct(e,t={}){let{isStatic:n}=(0,N.useContext)(m),r=()=>_(e)?e.get():e;if(n)return at(r);let i=nt(r());return(0,N.useInsertionEffect)(()=>$e(i,e,t),[i,JSON.stringify(t)]),i}function lt(e,t={}){return ct(e,{type:`spring`,...t})}var ut={name:`aperture`,size:24,node:[[`circle`,{cx:`12`,cy:`12`,r:`10`,key:`1mglay`}],[`path`,{d:`m14.31 8 5.74 9.94`,key:`1y6ab4`}],[`path`,{d:`M9.69 8h11.48`,key:`1wxppr`}],[`path`,{d:`m7.38 12 5.74-9.94`,key:`1grp0k`}],[`path`,{d:`M9.69 16 3.95 6.06`,key:`libnyf`}],[`path`,{d:`M14.31 16H2.83`,key:`x5fava`}],[`path`,{d:`m16.62 12-5.74 9.94`,key:`1vwawt`}]]};ut.node;var dt=_e(ut),ft={name:`columns-3`,size:24,node:[[`rect`,{width:`18`,height:`18`,x:`3`,y:`3`,rx:`2`,key:`afitv7`}],[`path`,{d:`M9 3v18`,key:`fh3hqa`}],[`path`,{d:`M15 3v18`,key:`14nvp0`}]],aliases:[`panels-left-right`]};ft.node;var pt=_e(ft),mt={name:`cone`,size:24,node:[[`path`,{d:`m20.9 18.55-8-15.98a1 1 0 0 0-1.8 0l-8 15.98`,key:`53pte7`}],[`ellipse`,{cx:`12`,cy:`19`,rx:`9`,ry:`3`,key:`1ji25f`}]]};mt.node;var ht=_e(mt),gt={name:`layers`,size:24,node:[[`path`,{d:`M12.83 2.18a2 2 0 0 0-1.66 0L2.6 6.08a1 1 0 0 0 0 1.83l8.58 3.91a2 2 0 0 0 1.66 0l8.58-3.9a1 1 0 0 0 0-1.83z`,key:`zw3jo`}],[`path`,{d:`M2 12a1 1 0 0 0 .58.91l8.6 3.91a2 2 0 0 0 1.65 0l8.58-3.9A1 1 0 0 0 22 12`,key:`1wduqc`}],[`path`,{d:`M2 17a1 1 0 0 0 .58.91l8.6 3.91a2 2 0 0 0 1.65 0l8.58-3.9A1 1 0 0 0 22 17`,key:`kqbvx6`}]],aliases:[`layers-3`]};gt.node;var _t=_e(gt),vt={name:`pencil`,size:24,node:[[`path`,{d:`M21.174 6.812a1 1 0 0 0-3.986-3.987L3.842 16.174a2 2 0 0 0-.5.83l-1.321 4.352a.5.5 0 0 0 .623.622l4.353-1.32a2 2 0 0 0 .83-.497z`,key:`1a8usu`}],[`path`,{d:`m15 5 4 4`,key:`1mk7zo`}]]};vt.node;var yt=_e(vt),bt={name:`square`,size:24,node:[[`rect`,{width:`18`,height:`18`,x:`3`,y:`3`,rx:`2`,key:`afitv7`}]]};bt.node;var xt=_e(bt),P=l(),St=e=>e,Ct={id:`bg-common`,titleKey:`options.visualizerBackgroundModeCommon`},wt={id:`bg-common-cover`,titleKey:`options.previewCoverBackgroundSettings`},Tt=({config:e,actions:t,t:n,onSliderPointerDown:r,onSliderCommit:i})=>{let a=e?.common,o=t?.common,s=a?.useCoverColorBg??!1;return(0,P.jsxs)(P.Fragment,{children:[(0,P.jsxs)(b,{def:Ct,bare:!0,children:[(0,P.jsx)(S,{label:n(`options.disableVisualizerVignette`),note:n(`options.disableVisualizerVignetteDesc`),checked:a?.disableVignette??!1,onChange:e=>o?.onDisableVignetteChange?.(e)}),(0,P.jsx)(S,{label:n(`options.disableVisualizerGeometricBackground`),note:n(`options.disableVisualizerGeometricBackgroundDesc`),checked:a?.disableGeometricBackground??!1,onChange:e=>o?.onDisableGeometricChange?.(e)})]}),(0,P.jsxs)(b,{def:wt,children:[(0,P.jsx)(S,{label:n(`theme.addCoverColor`),note:n(`options.coverColorBackgroundDesc`),checked:s,onChange:e=>o?.onCoverColorChange?.(e)}),(0,P.jsx)(c,{when:s,children:(0,P.jsx)(E,{sub:!0,label:n(`options.previewCoverBackgroundOpacity`),value:a?.opacity??.75,min:0,max:1,step:.05,format:w,onChange:e=>o?.onOpacityChange?.(e),onDragStart:r,onDragEnd:i})})]})]})},Et=`data-picture-arriving`,Dt=(0,N.createContext)(null),Ot=()=>{let e=(0,N.useContext)(Dt);return(0,N.useLayoutEffect)(()=>{e?.claim()},[e]),(0,N.useCallback)(()=>e?.drawn(),[e])},kt=(0,N.createContext)(!1),At=()=>(0,N.useContext)(kt),jt=e=>Math.max(0,Math.min(1,e)),Mt=(e,t)=>t>=1?1:jt((e-t)/(1-t)),Nt=e=>1-(1-e)**3,Pt=(e,t)=>e.length===t.length&&e.every((e,n)=>e===t[n]),Ft=(e,t,n)=>{let r=e.join(`|`),i=(0,N.useMemo)(()=>r.split(`|`),[r]),[a,o]=(0,N.useState)(i),s=(0,N.useRef)(i);return(0,N.useEffect)(()=>{let e=s.current,r=e=>{s.current=e,o(e)};if(Pt(e,i))return;if(t<=0||e.length!==i.length){r(i);return}let a=t=>t>=1?i:i.map((n,r)=>Me(e[r],n,t)),c=n?.get()??1;if(n&&c<1)return n.on(`change`,e=>r(a(Mt(e,c))));let l=performance.now(),u=0,d=e=>{let n=Math.min(1,(e-l)/t);r(a(n>=1?1:Nt(n))),n<1&&(u=requestAnimationFrame(d))};return u=requestAnimationFrame(d),()=>cancelAnimationFrame(u)},[i,t,n]),t<=0?i:a},F=24,It=96,Lt=()=>{if(typeof navigator>`u`)return!1;let e=navigator.userAgent,t=/iPad|iPhone|iPod/i.test(e)||navigator.platform===`MacIntel`&&navigator.maxTouchPoints>1,n=/WebKit/i.test(e),r=/CriOS|FxiOS|EdgiOS|OPiOS|DuckDuckGo|YaBrowser|GSA/i.test(e);return t&&n&&!r},Rt=e=>new Promise(t=>{if(typeof document>`u`){t(null);return}let n=new Image;n.crossOrigin=`anonymous`,n.decoding=`async`,n.onload=()=>{try{let e=document.createElement(`canvas`),r=document.createElement(`canvas`);e.width=F,e.height=F,r.width=It,r.height=It;let i=e.getContext(`2d`),a=r.getContext(`2d`);if(!i||!a){t(null);return}let o=n.naturalWidth||n.width,s=n.naturalHeight||n.height,c=Math.min(o,s),l=Math.max(0,(o-c)/2),u=Math.max(0,(s-c)/2);i.imageSmoothingEnabled=!0,i.imageSmoothingQuality=`high`,i.drawImage(n,l,u,c,c,0,0,F,F),a.imageSmoothingEnabled=!0,a.imageSmoothingQuality=`high`,a.globalAlpha=1,a.drawImage(e,0,0,F,F,0,0,It,It),[{x:-8,y:-8,size:112,alpha:.22},{x:6,y:0,size:It,alpha:.14},{x:0,y:6,size:It,alpha:.14}].forEach(({x:t,y:n,size:r,alpha:i})=>{a.globalAlpha=i,a.drawImage(e,0,0,F,F,t,n,r,r)}),a.globalAlpha=1,t(r.toDataURL(`image/jpeg`,.72))}catch(e){console.warn(`[FluidBackground] Failed to build soft focus cover`,e),t(null)}},n.onerror=()=>t(null),n.src=e}),zt=320,Bt=640,Vt=1e3,Ht=(e,t)=>{e.fillStyle=`#000`,e.fillStyle=t;let n=String(e.fillStyle),[r,i,a]=n.startsWith(`#`)?[1,3,5].map(e=>parseInt(n.slice(e,e+2),16)):n.match(/[\d.]+/g)??[`0`,`0`,`0`];return[n,`rgba(${r}, ${i}, ${a}, 0)`]},Ut=(e,t)=>{let n=document.createElement(`canvas`);return n.width=e,n.height=t,n},Wt=null,Gt=()=>{if(Wt!==null)return Wt;try{let e=Ut(4,1).getContext(`2d`,{willReadFrequently:!0});!e||typeof e.filter!=`string`?Wt=!1:(e.filter=`blur(1px)`,e.fillStyle=`#fff`,e.fillRect(2,0,1,1),Wt=e.getImageData(1,0,1,1).data[3]>0)}catch{Wt=!1}return Wt},Kt=(e,t)=>{let{width:n,height:r}=e,i=n/Math.max(1,t*2.5),a=[],o=n,s=r;for(;o/2>=i&&o>2&&s>2;)o=Math.ceil(o/2),s=Math.ceil(s/2),a.push([o,s]);let c=[...a,...a.slice(0,-1).reverse(),[n,r]],l=e;for(let[e,t]of c){let n=Ut(e,t),r=n.getContext(`2d`);if(!r)return l;r.imageSmoothingEnabled=!0,r.imageSmoothingQuality=`high`,r.drawImage(l,0,0,e,t),l=n}return l},qt=(e,t,n,r)=>{let i=Ut(t,n),a=i.getContext(`2d`);if(!a)return null;let o=Math.max(t/e.width,n/e.height)*1.5,s=e.width*o,c=e.height*o,l=60*t/r,u=Gt();return u&&(a.filter=`blur(${l}px)`),a.imageSmoothingEnabled=!0,a.imageSmoothingQuality=`high`,a.drawImage(e,(t-s)/2,(n-c)/2,s,c),u?i:Kt(i,l)},Jt=(e,t,n,r)=>{let i=e.getContext(`2d`);if(!i)return;let{width:a,height:o}=e;if(i.clearRect(0,0,a,o),!t)return;i.drawImage(t,0,0,a,o);let s=Math.hypot(a,o),c=a*o/s,l=o/s*c,u=a/s*c,d=i.createLinearGradient(a/2-l,o/2-u,a/2+l,o/2+u),[f,p]=Ht(i,n),[m,h]=Ht(i,r);d.addColorStop(0,f),d.addColorStop(.5,p),d.addColorStop(.5,h),d.addColorStop(1,m),i.globalCompositeOperation=`overlay`,i.globalAlpha=.4,i.fillStyle=d,i.fillRect(0,0,a,o),i.globalCompositeOperation=`source-over`,i.globalAlpha=1},Yt=({image:e,primaryColor:t,secondaryColor:n,onDrawn:r})=>{let i=(0,N.useRef)(null),[a,o]=(0,N.useState)(null);(0,N.useLayoutEffect)(()=>{let e=i.current;if(!e)return;let t=()=>{let t=e.clientWidth,n=e.clientHeight;o(e=>e&&e.width===t&&e.height===n?e:{width:t,height:n})};if(t(),typeof ResizeObserver>`u`)return;let n=new ResizeObserver(t);return n.observe(e),()=>n.disconnect()},[]);let s=(0,N.useRef)(r);(0,N.useLayoutEffect)(()=>{s.current=r});let c=(0,N.useRef)(!1),l=(0,N.useRef)(null);return(0,N.useLayoutEffect)(()=>{let r=i.current;if(!r||!a)return;if(a.width>0&&a.height>0){let i=Math.max(1,Math.round(zt*a.height/a.width));(r.width!==zt||r.height!==i)&&(r.width=zt,r.height=i);let o=l.current;e?(!o||o.image!==e||o.width!==r.width||o.height!==r.height||o.cssWidth!==a.width)&&(o={image:e,width:r.width,height:r.height,cssWidth:a.width,canvas:qt(e,r.width,r.height,a.width)}):o=null,l.current=o,Jt(r,o?.canvas??null,t,n)}if(c.current)return;let o=requestAnimationFrame(()=>{c.current=!0,s.current()});return()=>cancelAnimationFrame(o)},[a,e,t,n]),(0,P.jsx)(`canvas`,{ref:i,"aria-hidden":`true`,className:`absolute inset-0 w-full h-full`})},Xt=(0,N.memo)(({coverUrl:e,theme:t})=>{let n=(0,N.useMemo)(Lt,[]),[r,i]=(0,N.useState)(null),[a,o]=Ft([t.primaryColor,t.secondaryColor],Vt);(0,N.useEffect)(()=>{let t=!1;return!n||!e?(i(null),()=>{t=!0}):(i(null),Rt(e).then(e=>{t||i(e)}),()=>{t=!0})},[e,n]);let c=Ot(),l=(0,N.useRef)(0),[u,d]=(0,N.useState)([]),[f,p]=(0,N.useState)(()=>new Set),m=(0,N.useRef)(new Set);(0,N.useEffect)(()=>{let e=new Set(u.map(e=>e.image));m.current.forEach(t=>{e.has(t)||(t.close(),m.current.delete(t))})},[u]),(0,N.useEffect)(()=>()=>{m.current.forEach(e=>e.close()),m.current.clear()},[]),(0,N.useEffect)(()=>{if(n)return;if(!e){d([]);return}let t=!1,r=new Image;return r.decoding=`async`,r.src=e,r.decode().then(()=>{let e=Math.min(1,Bt/Math.max(r.naturalWidth,r.naturalHeight));return createImageBitmap(r,{resizeWidth:Math.max(1,Math.round(r.naturalWidth*e)),resizeHeight:Math.max(1,Math.round(r.naturalHeight*e)),resizeQuality:`high`})}).then(n=>{if(t){n.close();return}m.current.add(n),d(t=>{let r=t[t.length-1];return r&&r.sourceCover===e?t:(l.current+=1,[...r?[r]:[],{image:n,sourceCover:e,key:l.current}])})},()=>{t||(d(t=>t.length>0?t:(l.current+=1,[{image:null,sourceCover:e,key:l.current}])),c())}),()=>{t=!0}},[e,n,c]);let h=At(),g=(0,N.useRef)(h);(0,N.useLayoutEffect)(()=>{g.current=h});let[_,v]=(0,N.useState)(null);(0,N.useEffect)(()=>{(!e||n)&&c()},[e,n,c]);let y=(0,N.useCallback)(e=>{g.current&&v(e),p(t=>t.has(e)?t:new Set(t).add(e)),c()},[c]),[b,x]=(0,N.useState)(null),S=u[u.length-1],C=!!e&&!n&&!(S&&S.sourceCover===e&&S.key===b),w=n?r??e??null:null,T=n&&!!r,E=(0,N.useMemo)(()=>({transform:`scale(${T?1.28:1.2}) translateZ(0)`,opacity:T?.94:.3,willChange:`transform, opacity`,backfaceVisibility:`hidden`,WebkitBackfaceVisibility:`hidden`}),[T]);return(0,P.jsxs)(`div`,{className:`absolute inset-0 w-full h-full overflow-hidden pointer-events-none z-0`,style:{isolation:`isolate`,contain:`paint`,transform:`translateZ(0)`},...C?{[Et]:``}:{},children:[e?(0,P.jsxs)(P.Fragment,{children:[n?(0,P.jsx)(`img`,{src:w??e,alt:``,"aria-hidden":`true`,draggable:!1,decoding:`async`,className:`absolute inset-0 w-full h-full object-cover transition-opacity duration-700 ease-out`,style:E}):(0,P.jsxs)(P.Fragment,{children:[(0,P.jsx)(`div`,{className:`absolute inset-0 w-full h-full transition-colors duration-1000`,style:{backgroundColor:t.backgroundColor,opacity:.8}}),u.map((e,t)=>{let n=t===u.length-1,r=f.has(e.key);return(0,P.jsx)(s.div,{className:`absolute inset-0 w-full h-full`,style:{willChange:`opacity`},initial:{opacity:+!n},animate:{opacity:n&&!r?0:1},transition:{duration:e.key===_?0:1.5,ease:`easeInOut`},onAnimationComplete:()=>{n&&r&&(d(t=>t.filter(t=>t.key===e.key)),p(t=>t.has(e.key)?new Set([e.key]):t),x(e.key))},children:(0,P.jsx)(Yt,{image:e.image,primaryColor:a,secondaryColor:o,onDrawn:()=>y(e.key)})},e.key)})]}),n&&(0,P.jsxs)(P.Fragment,{children:[!T&&(0,P.jsx)(`img`,{src:e,alt:``,"aria-hidden":`true`,draggable:!1,decoding:`async`,className:`absolute inset-0 w-full h-full object-cover`,style:{transform:`scale(1.36) translateZ(0)`,opacity:.12,willChange:`transform, opacity`,backfaceVisibility:`hidden`,WebkitBackfaceVisibility:`hidden`}}),(0,P.jsx)(`div`,{className:`absolute inset-0 w-full h-full`,style:{backgroundColor:t.backgroundColor,opacity:.28}}),(0,P.jsx)(`div`,{className:`absolute inset-0 w-full h-full`,style:{background:`radial-gradient(circle at 20% 20%, ${t.accentColor}55 0%, transparent 42%), radial-gradient(circle at 80% 28%, ${t.secondaryColor}50 0%, transparent 44%), radial-gradient(circle at 50% 78%, ${t.primaryColor}28 0%, transparent 52%)`,opacity:T?.52:.7}})]})]}):(0,P.jsx)(`div`,{className:`absolute inset-0 w-full h-full transition-colors duration-1000`,style:{backgroundColor:t.backgroundColor,opacity:.8}}),(!e||n||S&&!S.image)&&(0,P.jsx)(`div`,{className:`absolute inset-0 w-full h-full`,style:{background:`linear-gradient(to bottom right, ${a}, transparent, ${o})`,opacity:n?.2:.4,mixBlendMode:n?`normal`:`overlay`}})]})},(e,t)=>{if(e.coverUrl!==t.coverUrl)return!1;let n=e.theme,r=t.theme;return n.backgroundColor===r.backgroundColor&&n.primaryColor===r.primaryColor&&n.secondaryColor===r.secondaryColor}),Zt=e=>{let t=e?.join(`
`)??``;return(0,N.useEffect)(()=>{t&&Le(t.split(`
`))},[t]),(0,N.useSyncExternalStore)(Re,ze,ze)},Qt=e=>{switch(e.type){case`circle`:return`bass`;case`square`:return`lowMid`;case`triangle`:return`mid`;case`cross`:return`treble`;default:return`default`}},$t=e=>e===`triangle`?`polygon(50% 0%, 0% 100%, 100% 100%)`:e===`cross`?`polygon(20% 0%, 0% 20%, 30% 50%, 0% 80%, 20% 100%, 50% 70%, 80% 100%, 100% 80%, 70% 50%, 100% 20%, 80% 0%, 50% 30%)`:`none`,en=(e,t)=>{let n=(e.type===`circle`||e.type===`square`)&&!e.filled;return{border:n?`1px solid ${t.secondaryColor}`:`none`,backgroundColor:n?`transparent`:t.secondaryColor,borderRadius:e.type===`circle`?`50%`:`0%`,opacity:e.opacity,clipPath:$t(e.type)}},tn=e=>({left:`${e.initialX}%`,top:`${e.initialY}%`,width:e.size,height:e.size,animationDuration:`${e.duration}s`,animationDelay:`${e.delay}s`,"--geometric-dir":e.reverse?-1:1,"--geometric-rotate":`${e.initialRotation}deg`}),nn=(e,t)=>{if(e.iconSlot===null||t.length===0)return null;let n=t[Math.floor(e.iconSlot*t.length)];return Ie(n)===`loading`?`loading`:Fe(n)},rn=({disabled:e=!1})=>e?null:(0,P.jsx)(`div`,{className:`absolute inset-0 pointer-events-none`,style:{background:`radial-gradient(circle, transparent 40%, rgba(0,0,0,0.6) 100%)`}}),an=({theme:e,audioPower:t,audioBands:n,shapes:r,particles:i,hideShapes:a,disableVignette:o,paused:c})=>{let l=e=>at(lt(e||t,{stiffness:300,damping:30}),[10,200],[.95,1.45]),u={bass:l(n?.bass),lowMid:l(n?.lowMid),mid:l(n?.mid),vocal:l(n?.vocal),treble:l(n?.treble),default:l(t)},d=e.lyricsIcons||[];return(0,P.jsxs)(`div`,{className:c?`absolute inset-0 geometric-paused`:`absolute inset-0`,children:[!a&&(0,P.jsxs)(P.Fragment,{children:[r.map(t=>{let n=nn(t,d),r=n===`loading`?null:n;return(0,P.jsxs)(`div`,{className:`absolute geometric-drift`,style:tn(t),children:[(0,P.jsx)(s.div,{className:`w-full h-full transition-[color,background-color,border-color,opacity] duration-1000`,style:{...en(t,e),...n===null?{}:{opacity:0},scale:u[Qt(t)]}}),t.iconSlot!==null&&(0,P.jsx)(`div`,{className:`absolute inset-0 transition-opacity duration-1000`,style:{opacity:+!!r},children:(0,P.jsx)(s.div,{className:`w-full h-full flex items-center justify-center geometric-pulse transition-colors duration-1000`,style:{color:e.secondaryColor,scale:u.vocal,animationDuration:`${t.duration*.5}s`,animationDelay:`${t.delay}s`,"--geometric-peak":t.opacity*3},children:r&&(0,P.jsx)(r,{size:t.size,strokeWidth:1,absoluteStrokeWidth:!0})})})]},t.id)}),i.map(t=>(0,P.jsx)(`div`,{className:`absolute rounded-full geometric-rise transition-colors duration-1000`,style:{backgroundColor:e.accentColor,width:t.size,height:t.size,left:`${t.left}%`,top:`${t.top}%`,animationDuration:`${t.duration}s`,animationDelay:`${t.delay}s`,"--geometric-peak":t.opacity}},`p-${t.id}`))]}),(0,P.jsx)(rn,{disabled:o})]})},on=({theme:e,audioPower:t,audioBands:n,seed:r,hideShapes:i=!1,disableVignette:a=!1,paused:o=!1})=>{Zt(e.lyricsIcons);let c=(0,N.useMemo)(()=>{let e=[`circle`,`square`,`triangle`,`cross`],t=0;return Array.from({length:15}).map((n,r)=>{let i=t<6&&Math.random()>.7?Math.random():null;return i!==null&&(t+=1),{id:r,type:e[Math.floor(Math.random()*e.length)],iconSlot:i,initialX:Math.random()*100,initialY:Math.random()*100,size:40+Math.random()*100,duration:i===null?30+Math.random()*30:20+Math.random()*20,delay:Math.random()*5,opacity:.11+Math.random()*.08,reverse:Math.random()>.5,filled:Math.random()<.3,initialRotation:Math.random()*360}})},[r]),l=(0,N.useMemo)(()=>Array.from({length:20}).map((e,t)=>({id:t,size:Math.random()*4+1,left:Math.random()*100,top:Math.random()*100,opacity:Math.random()*.3,duration:15+Math.random()*20,delay:Math.random()*10})),[r]);return(0,P.jsx)(s.div,{className:`absolute inset-0`,initial:!1,animate:{opacity:1},exit:{opacity:0},transition:{duration:.6,ease:`easeInOut`},children:(0,P.jsx)(an,{theme:e,audioPower:t,audioBands:n,shapes:c,particles:l,hideShapes:i,disableVignette:a,paused:o})})},sn=N.memo(e=>{let t=String(e.seed??`default`);return(0,P.jsx)(`div`,{className:`absolute inset-0 overflow-hidden pointer-events-none`,children:(0,P.jsx)(p,{mode:`sync`,children:(0,P.jsx)(on,{...e},t)})})},(e,t)=>{if(e.seed!==t.seed||e.audioPower!==t.audioPower||e.hideShapes!==t.hideShapes||e.disableVignette!==t.disableVignette||e.paused!==t.paused)return!1;let n=e.audioBands,r=t.audioBands;if(!n!=!r)return!1;let i=!0;if(n&&r&&(i=n.bass===r.bass&&n.lowMid===r.lowMid&&n.mid===r.mid&&n.vocal===r.vocal&&n.treble===r.treble),!i)return!1;let a=e.theme,o=t.theme,s=a.backgroundColor===o.backgroundColor&&a.primaryColor===o.primaryColor&&a.secondaryColor===o.secondaryColor&&a.accentColor===o.accentColor,c=!!(a.lyricsIcons===o.lyricsIcons||a.lyricsIcons?.length===o.lyricsIcons?.length&&a.lyricsIcons?.every((e,t)=>e===o.lyricsIcons?.[t]));return s&&c}),cn=e({default:()=>ln}),ln=St({mode:`common`,order:10,labelKey:`options.visualizerBackgroundModeCommon`,labelFallback:`Common`,glyph:(0,P.jsxs)(P.Fragment,{children:[(0,P.jsx)(`path`,{d:`M4 17l5-8 5 8z`}),(0,P.jsx)(`circle`,{cx:`17.5`,cy:`8.5`,r:`3`,opacity:`0.55`})]}),command:{title:`Background: Common`,description:`Switch background to general layout`,keywords:[`background general`,`common`,`general`,`通用背景`,`ty`,`背景切换到 通用`,`背景切换到通用`]},song:({config:e,coverUrl:t,seed:n,staticMode:r})=>[r?null:n??null,e?.common?.useCoverColorBg?t??null:null],render:({config:e,theme:t,coverUrl:n,audioPower:r,audioBands:i,seed:a,staticMode:o,paused:s})=>{let c=e?.common,l=c?.useCoverColorBg??!1;return(0,P.jsxs)(P.Fragment,{children:[l&&(0,P.jsx)(`div`,{className:`absolute inset-0 z-0`,children:(0,P.jsx)(Xt,{coverUrl:n,theme:t})}),(0,P.jsx)(`div`,{className:`absolute inset-0 z-0 transition-all duration-1000`,style:{backgroundColor:t.backgroundColor,opacity:l?c?.opacity??.75:1}}),!o&&(0,P.jsx)(`div`,{className:`absolute inset-0 z-0`,children:(0,P.jsx)(sn,{theme:t,audioPower:r,audioBands:i,seed:a,hideShapes:c?.disableGeometricBackground??!1,disableVignette:c?.disableVignette??!1,paused:s})})]})},renderSettingsPanel:e=>(0,P.jsx)(Tt,{...e}),renderQuickControls:({config:e,actions:t,t:n})=>{let r=e?.common?.useCoverColorBg??!1,i=!(e?.common?.disableVignette??!1);return(0,P.jsxs)(P.Fragment,{children:[(0,P.jsx)(Se,{active:r,label:n(r?`theme.addCoverColor`:`theme.useDefaultColor`),onToggle:()=>t?.common?.onCoverColorChange?.(!r),children:(0,P.jsx)(ht,{size:14})}),(0,P.jsx)(Se,{active:i,label:n(`options.visualizerVignette`),onToggle:()=>t?.common?.onDisableVignetteChange?.(i),children:(0,P.jsx)(dt,{size:14})})]})},resetSettings:e=>{e?.common?.onOpacityChange?.(.75),e?.common?.onCoverColorChange?.(!1),e?.common?.onDisableVignetteChange?.(!1),e?.common?.onDisableGeometricChange?.(!1)}}),un=`#version 300 es
precision mediump float;

layout(location = 0) in vec4 a_position;

uniform vec2 u_resolution;
uniform float u_pixelRatio;
uniform float u_imageAspectRatio;
uniform float u_originX;
uniform float u_originY;
uniform float u_worldWidth;
uniform float u_worldHeight;
uniform float u_fit;
uniform float u_scale;
uniform float u_rotation;
uniform float u_offsetX;
uniform float u_offsetY;

out vec2 v_objectUV;
out vec2 v_objectBoxSize;
out vec2 v_responsiveUV;
out vec2 v_responsiveBoxGivenSize;
out vec2 v_patternUV;
out vec2 v_patternBoxSize;
out vec2 v_imageUV;

vec3 getBoxSize(float boxRatio, vec2 givenBoxSize) {
  vec2 box = vec2(0.);
  // fit = none
  box.x = boxRatio * min(givenBoxSize.x / boxRatio, givenBoxSize.y);
  float noFitBoxWidth = box.x;
  if (u_fit == 1.) { // fit = contain
    box.x = boxRatio * min(u_resolution.x / boxRatio, u_resolution.y);
  } else if (u_fit == 2.) { // fit = cover
    box.x = boxRatio * max(u_resolution.x / boxRatio, u_resolution.y);
  }
  box.y = box.x / boxRatio;
  return vec3(box, noFitBoxWidth);
}

void main() {
  gl_Position = a_position;

  vec2 uv = gl_Position.xy * .5;
  vec2 boxOrigin = vec2(.5 - u_originX, u_originY - .5);
  vec2 givenBoxSize = vec2(u_worldWidth, u_worldHeight);
  givenBoxSize = max(givenBoxSize, vec2(1.)) * u_pixelRatio;
  float r = u_rotation * 3.14159265358979323846 / 180.;
  mat2 graphicRotation = mat2(cos(r), sin(r), -sin(r), cos(r));
  vec2 graphicOffset = vec2(-u_offsetX, u_offsetY);


  // ===================================================

  float fixedRatio = 1.;
  vec2 fixedRatioBoxGivenSize = vec2(
  (u_worldWidth == 0.) ? u_resolution.x : givenBoxSize.x,
  (u_worldHeight == 0.) ? u_resolution.y : givenBoxSize.y
  );

  v_objectBoxSize = getBoxSize(fixedRatio, fixedRatioBoxGivenSize).xy;
  vec2 objectWorldScale = u_resolution.xy / v_objectBoxSize;

  v_objectUV = uv;
  v_objectUV *= objectWorldScale;
  v_objectUV += boxOrigin * (objectWorldScale - 1.);
  v_objectUV += graphicOffset;
  v_objectUV /= u_scale;
  v_objectUV = graphicRotation * v_objectUV;

  // ===================================================

  v_responsiveBoxGivenSize = vec2(
  (u_worldWidth == 0.) ? u_resolution.x : givenBoxSize.x,
  (u_worldHeight == 0.) ? u_resolution.y : givenBoxSize.y
  );
  float responsiveRatio = v_responsiveBoxGivenSize.x / v_responsiveBoxGivenSize.y;
  vec2 responsiveBoxSize = getBoxSize(responsiveRatio, v_responsiveBoxGivenSize).xy;
  vec2 responsiveBoxScale = u_resolution.xy / responsiveBoxSize;

  #ifdef ADD_HELPERS
  v_responsiveHelperBox = uv;
  v_responsiveHelperBox *= responsiveBoxScale;
  v_responsiveHelperBox += boxOrigin * (responsiveBoxScale - 1.);
  #endif

  v_responsiveUV = uv;
  v_responsiveUV *= responsiveBoxScale;
  v_responsiveUV += boxOrigin * (responsiveBoxScale - 1.);
  v_responsiveUV += graphicOffset;
  v_responsiveUV /= u_scale;
  v_responsiveUV.x *= responsiveRatio;
  v_responsiveUV = graphicRotation * v_responsiveUV;
  v_responsiveUV.x /= responsiveRatio;

  // ===================================================

  float patternBoxRatio = givenBoxSize.x / givenBoxSize.y;
  vec2 patternBoxGivenSize = vec2(
  (u_worldWidth == 0.) ? u_resolution.x : givenBoxSize.x,
  (u_worldHeight == 0.) ? u_resolution.y : givenBoxSize.y
  );
  patternBoxRatio = patternBoxGivenSize.x / patternBoxGivenSize.y;

  vec3 boxSizeData = getBoxSize(patternBoxRatio, patternBoxGivenSize);
  v_patternBoxSize = boxSizeData.xy;
  float patternBoxNoFitBoxWidth = boxSizeData.z;
  vec2 patternBoxScale = u_resolution.xy / v_patternBoxSize;

  v_patternUV = uv;
  v_patternUV += graphicOffset / patternBoxScale;
  v_patternUV += boxOrigin;
  v_patternUV -= boxOrigin / patternBoxScale;
  v_patternUV *= u_resolution.xy;
  v_patternUV /= u_pixelRatio;
  if (u_fit > 0.) {
    v_patternUV *= (patternBoxNoFitBoxWidth / v_patternBoxSize.x);
  }
  v_patternUV /= u_scale;
  v_patternUV = graphicRotation * v_patternUV;
  v_patternUV += boxOrigin / patternBoxScale;
  v_patternUV -= boxOrigin;
  // x100 is a default multiplier between vertex and fragmant shaders
  // we use it to avoid UV presision issues
  v_patternUV *= .01;

  // ===================================================

  vec2 imageBoxSize;
  if (u_fit == 1.) { // contain
    imageBoxSize.x = min(u_resolution.x / u_imageAspectRatio, u_resolution.y) * u_imageAspectRatio;
  } else if (u_fit == 2.) { // cover
    imageBoxSize.x = max(u_resolution.x / u_imageAspectRatio, u_resolution.y) * u_imageAspectRatio;
  } else {
    imageBoxSize.x = min(10.0, 10.0 / u_imageAspectRatio * u_imageAspectRatio);
  }
  imageBoxSize.y = imageBoxSize.x / u_imageAspectRatio;
  vec2 imageBoxScale = u_resolution.xy / imageBoxSize;

  v_imageUV = uv;
  v_imageUV *= imageBoxScale;
  v_imageUV += boxOrigin * (imageBoxScale - 1.);
  v_imageUV += graphicOffset;
  v_imageUV /= u_scale;
  v_imageUV.x *= u_imageAspectRatio;
  v_imageUV = graphicRotation * v_imageUV;
  v_imageUV.x /= u_imageAspectRatio;

  v_imageUV += .5;
  v_imageUV.y = 1. - v_imageUV.y;
}`,dn=8294400,fn=class{parentElement;canvasElement;gl;program=null;uniformLocations={};fragmentShader;rafId=null;lastRenderTime=0;currentFrame=0;speed=0;currentSpeed=0;providedUniforms;mipmaps=[];hasBeenDisposed=!1;resolutionChanged=!0;textures=new Map;minPixelRatio;maxPixelCount;isSafari=gn();uniformCache={};textureUnitMap=new Map;ownerDocument;constructor(e,t,n,r,i=0,a=0,o=2,s=dn,c=[]){if(e?.nodeType===1)this.parentElement=e;else throw Error(`Paper Shaders: parent element must be an HTMLElement`);if(this.ownerDocument=e.ownerDocument,!this.ownerDocument.querySelector(`style[data-paper-shader]`)){let e=this.ownerDocument.createElement(`style`);e.innerHTML=hn,e.setAttribute(`data-paper-shader`,``),this.ownerDocument.head.prepend(e)}let l=this.ownerDocument.createElement(`canvas`);this.canvasElement=l,this.parentElement.prepend(l),this.fragmentShader=t,this.providedUniforms=n,this.mipmaps=c,this.currentFrame=a,this.minPixelRatio=o,this.maxPixelCount=s;let u=l.getContext(`webgl2`,r);if(!u)throw Error(`Paper Shaders: WebGL is not supported in this browser`);this.gl=u,this.initProgram(),this.setupPositionAttribute(),this.setupUniforms(),this.setUniformValues(this.providedUniforms),this.setupResizeObserver(),visualViewport?.addEventListener(`resize`,this.handleVisualViewportChange),this.setupIntersectionObserver(),this.setSpeed(i),this.parentElement.setAttribute(`data-paper-shader`,``),this.parentElement.paperShaderMount=this,this.ownerDocument.addEventListener(`visibilitychange`,this.handleDocumentVisibilityChange)}initProgram=()=>{let e=mn(this.gl,un,this.fragmentShader);e&&(this.program=e)};setupPositionAttribute=()=>{let e=this.gl.getAttribLocation(this.program,`a_position`),t=this.gl.createBuffer();this.gl.bindBuffer(this.gl.ARRAY_BUFFER,t),this.gl.bufferData(this.gl.ARRAY_BUFFER,new Float32Array([-1,-1,1,-1,-1,1,-1,1,1,-1,1,1]),this.gl.STATIC_DRAW),this.gl.enableVertexAttribArray(e),this.gl.vertexAttribPointer(e,2,this.gl.FLOAT,!1,0,0)};setupUniforms=()=>{let e={u_time:this.gl.getUniformLocation(this.program,`u_time`),u_pixelRatio:this.gl.getUniformLocation(this.program,`u_pixelRatio`),u_resolution:this.gl.getUniformLocation(this.program,`u_resolution`)};Object.entries(this.providedUniforms).forEach(([t,n])=>{if(e[t]=this.gl.getUniformLocation(this.program,t),n instanceof HTMLImageElement){let n=`${t}AspectRatio`;e[n]=this.gl.getUniformLocation(this.program,n)}}),this.uniformLocations=e};renderScale=1;parentWidth=0;parentHeight=0;parentDevicePixelWidth=0;parentDevicePixelHeight=0;devicePixelsSupported=!1;intersectionObserver=null;isInViewport=!0;resizeObserver=null;setupResizeObserver=()=>{this.resizeObserver=new ResizeObserver(([e])=>{if(e?.borderBoxSize[0]){let t=e.devicePixelContentBoxSize?.[0];t!==void 0&&(this.devicePixelsSupported=!0,this.parentDevicePixelWidth=t.inlineSize,this.parentDevicePixelHeight=t.blockSize),this.parentWidth=e.borderBoxSize[0].inlineSize,this.parentHeight=e.borderBoxSize[0].blockSize}this.handleResize()}),this.resizeObserver.observe(this.parentElement)};setupIntersectionObserver=()=>{let e=this.ownerDocument.defaultView;e?.IntersectionObserver&&(this.intersectionObserver=new e.IntersectionObserver(([e])=>{this.isInViewport=e?.isIntersecting??!0,this.updateCurrentSpeed()}),this.intersectionObserver.observe(this.parentElement))};handleVisualViewportChange=()=>{this.resizeObserver?.disconnect(),this.setupResizeObserver()};handleResize=()=>{let e=0,t=0,n=Math.max(1,window.devicePixelRatio),r=visualViewport?.scale??1;if(this.devicePixelsSupported){let i=Math.max(1,this.minPixelRatio/n);e=this.parentDevicePixelWidth*i*r,t=this.parentDevicePixelHeight*i*r}else{let i=Math.max(n,this.minPixelRatio)*r;if(this.isSafari){let e=_n(this.ownerDocument);i*=Math.max(1,e)}e=Math.round(this.parentWidth)*i,t=Math.round(this.parentHeight)*i}let i=Math.sqrt(this.maxPixelCount)/Math.sqrt(e*t),a=Math.min(1,i),o=Math.round(e*a),s=Math.round(t*a),c=o/Math.round(this.parentWidth);(this.canvasElement.width!==o||this.canvasElement.height!==s||this.renderScale!==c)&&(this.renderScale=c,this.canvasElement.width=o,this.canvasElement.height=s,this.resolutionChanged=!0,this.gl.viewport(0,0,this.gl.canvas.width,this.gl.canvas.height),this.render(performance.now()))};render=e=>{if(this.hasBeenDisposed)return;if(this.program===null){console.warn(`Tried to render before program or gl was initialized`);return}let t=e-this.lastRenderTime;this.lastRenderTime=e,this.currentSpeed!==0&&(this.currentFrame+=t*this.currentSpeed),this.gl.clear(this.gl.COLOR_BUFFER_BIT),this.gl.useProgram(this.program),this.gl.uniform1f(this.uniformLocations.u_time,this.currentFrame*.001),this.resolutionChanged&&=(this.gl.uniform2f(this.uniformLocations.u_resolution,this.gl.canvas.width,this.gl.canvas.height),this.gl.uniform1f(this.uniformLocations.u_pixelRatio,this.renderScale),!1),this.gl.drawArrays(this.gl.TRIANGLES,0,6),this.currentSpeed===0?this.rafId=null:this.requestRender()};requestRender=()=>{this.rafId!==null&&cancelAnimationFrame(this.rafId),this.rafId=requestAnimationFrame(this.render)};setTextureUniform=(e,t)=>{if(!t.complete||t.naturalWidth===0)throw Error(`Paper Shaders: image for uniform ${e} must be fully loaded`);let n=this.textures.get(e);n&&this.gl.deleteTexture(n),this.textureUnitMap.has(e)||this.textureUnitMap.set(e,this.textureUnitMap.size);let r=this.textureUnitMap.get(e);this.gl.activeTexture(this.gl.TEXTURE0+r);let i=this.gl.createTexture();this.gl.bindTexture(this.gl.TEXTURE_2D,i),this.gl.texParameteri(this.gl.TEXTURE_2D,this.gl.TEXTURE_WRAP_S,this.gl.CLAMP_TO_EDGE),this.gl.texParameteri(this.gl.TEXTURE_2D,this.gl.TEXTURE_WRAP_T,this.gl.CLAMP_TO_EDGE),this.gl.texParameteri(this.gl.TEXTURE_2D,this.gl.TEXTURE_MIN_FILTER,this.gl.LINEAR),this.gl.texParameteri(this.gl.TEXTURE_2D,this.gl.TEXTURE_MAG_FILTER,this.gl.LINEAR),this.gl.texImage2D(this.gl.TEXTURE_2D,0,this.gl.RGBA,this.gl.RGBA,this.gl.UNSIGNED_BYTE,t),this.mipmaps.includes(e)&&(this.gl.generateMipmap(this.gl.TEXTURE_2D),this.gl.texParameteri(this.gl.TEXTURE_2D,this.gl.TEXTURE_MIN_FILTER,this.gl.LINEAR_MIPMAP_LINEAR));let a=this.gl.getError();if(a!==this.gl.NO_ERROR||i===null){console.error(`Paper Shaders: WebGL error when uploading texture:`,a);return}this.textures.set(e,i);let o=this.uniformLocations[e];if(o){this.gl.uniform1i(o,r);let n=`${e}AspectRatio`,i=this.uniformLocations[n];if(i){let e=t.naturalWidth/t.naturalHeight;this.gl.uniform1f(i,e)}}};areUniformValuesEqual=(e,t)=>e===t?!0:Array.isArray(e)&&Array.isArray(t)&&e.length===t.length?e.every((e,n)=>this.areUniformValuesEqual(e,t[n])):!1;setUniformValues=e=>{this.gl.useProgram(this.program),Object.entries(e).forEach(([e,t])=>{let n=t;if(t instanceof HTMLImageElement&&(n=`${t.src.slice(0,200)}|${t.naturalWidth}x${t.naturalHeight}`),this.areUniformValuesEqual(this.uniformCache[e],n))return;this.uniformCache[e]=n;let r=this.uniformLocations[e];if(!r){console.warn(`Uniform location for ${e} not found`);return}if(t instanceof HTMLImageElement)this.setTextureUniform(e,t);else if(Array.isArray(t)){let n=null,i=null;if(t[0]!==void 0&&Array.isArray(t[0])){let r=t[0].length;if(t.every(e=>e.length===r))n=t.flat(),i=r;else{console.warn(`All child arrays must be the same length for ${e}`);return}}else n=t,i=n.length;switch(i){case 2:this.gl.uniform2fv(r,n);break;case 3:this.gl.uniform3fv(r,n);break;case 4:this.gl.uniform4fv(r,n);break;case 9:this.gl.uniformMatrix3fv(r,!1,n);break;case 16:this.gl.uniformMatrix4fv(r,!1,n);break;default:console.warn(`Unsupported uniform array length: ${i}`)}}else typeof t==`number`?this.gl.uniform1f(r,t):typeof t==`boolean`?this.gl.uniform1i(r,+!!t):console.warn(`Unsupported uniform type for ${e}: ${typeof t}`)})};getCurrentFrame=()=>this.currentFrame;setFrame=e=>{this.currentFrame=e,this.lastRenderTime=performance.now(),this.render(performance.now())};setSpeed=(e=1)=>{this.speed=e,this.updateCurrentSpeed()};updateCurrentSpeed=()=>{this.setCurrentSpeed(this.ownerDocument.hidden||!this.isInViewport?0:this.speed)};setCurrentSpeed=e=>{this.currentSpeed=e,this.rafId===null&&e!==0&&(this.lastRenderTime=performance.now(),this.rafId=requestAnimationFrame(this.render)),this.rafId!==null&&e===0&&(cancelAnimationFrame(this.rafId),this.rafId=null)};setMaxPixelCount=(e=dn)=>{this.maxPixelCount=e,this.handleResize()};setMinPixelRatio=(e=2)=>{this.minPixelRatio=e,this.handleResize()};setUniforms=e=>{this.setUniformValues(e),this.providedUniforms={...this.providedUniforms,...e},this.render(performance.now())};handleDocumentVisibilityChange=()=>{this.updateCurrentSpeed()};dispose=()=>{this.hasBeenDisposed=!0,this.rafId!==null&&(cancelAnimationFrame(this.rafId),this.rafId=null),this.gl&&this.program&&(this.textures.forEach(e=>{this.gl.deleteTexture(e)}),this.textures.clear(),this.gl.deleteProgram(this.program),this.program=null,this.gl.bindBuffer(this.gl.ARRAY_BUFFER,null),this.gl.bindBuffer(this.gl.ELEMENT_ARRAY_BUFFER,null),this.gl.bindRenderbuffer(this.gl.RENDERBUFFER,null),this.gl.bindFramebuffer(this.gl.FRAMEBUFFER,null),this.gl.getError()),this.resizeObserver&&=(this.resizeObserver.disconnect(),null),this.intersectionObserver&&=(this.intersectionObserver.disconnect(),null),visualViewport?.removeEventListener(`resize`,this.handleVisualViewportChange),this.ownerDocument.removeEventListener(`visibilitychange`,this.handleDocumentVisibilityChange),this.uniformLocations={},this.canvasElement.remove(),delete this.parentElement.paperShaderMount}};function pn(e,t,n){let r=e.createShader(t);return r?(e.shaderSource(r,n),e.compileShader(r),e.getShaderParameter(r,e.COMPILE_STATUS)?r:(console.error(`An error occurred compiling the shaders: `+e.getShaderInfoLog(r)),e.deleteShader(r),null)):null}function mn(e,t,n){let r=e.getShaderPrecisionFormat(e.FRAGMENT_SHADER,e.MEDIUM_FLOAT),i=r?r.precision:null;i&&i<23&&(t=t.replace(/precision\s+(lowp|mediump)\s+float;/g,`precision highp float;`),n=n.replace(/precision\s+(lowp|mediump)\s+float/g,`precision highp float`).replace(/\b(uniform|varying|attribute)\s+(lowp|mediump)\s+(\w+)/g,`$1 highp $3`));let a=pn(e,e.VERTEX_SHADER,t),o=pn(e,e.FRAGMENT_SHADER,n);if(!a||!o)return null;let s=e.createProgram();return s?(e.attachShader(s,a),e.attachShader(s,o),e.linkProgram(s),e.getProgramParameter(s,e.LINK_STATUS)?(e.detachShader(s,a),e.detachShader(s,o),e.deleteShader(a),e.deleteShader(o),s):(console.error(`Unable to initialize the shader program: `+e.getProgramInfoLog(s)),e.deleteProgram(s),e.deleteShader(a),e.deleteShader(o),null)):null}var hn=`@layer paper-shaders {
  :where([data-paper-shader]) {
    isolation: isolate;
    position: relative;

    & canvas {
      contain: strict;
      display: block;
      position: absolute;
      inset: 0;
      z-index: -1;
      width: 100%;
      height: 100%;
      border-radius: inherit;
      corner-shape: inherit;
    }
  }
}`;function gn(){let e=navigator.userAgent.toLowerCase();return e.includes(`safari`)&&!e.includes(`chrome`)&&!e.includes(`android`)}function _n(e){let t=visualViewport?.scale??1,n=visualViewport?.width??window.innerWidth,r=window.innerWidth-e.documentElement.clientWidth,i=t*n+r,a=outerWidth/i,o=Math.round(100*a);return o%5==0?o/100:o===33?1/3:o===67?2/3:o===133?4/3:a}var I={fit:`contain`,scale:1,rotation:0,offsetX:0,offsetY:0,originX:.5,originY:.5,worldWidth:0,worldHeight:0},vn={fit:`none`,scale:1,rotation:0,offsetX:0,offsetY:0,originX:.5,originY:.5,worldWidth:0,worldHeight:0},yn={none:0,contain:1,cover:2},bn=`
#define TWO_PI 6.28318530718
#define PI 3.14159265358979323846
`,xn=`
vec2 rotate(vec2 uv, float th) {
  return mat2(cos(th), sin(th), -sin(th), cos(th)) * uv;
}
`,Sn=`
  float hash11(float p) {
    p = fract(p * 0.3183099) + 0.1;
    p *= p + 19.19;
    return fract(p * p);
  }
`,Cn=`
  float hash21(vec2 p) {
    p = fract(p * vec2(0.3183099, 0.3678794)) + 0.1;
    p += dot(p, p + 19.19);
    return fract(p.x * p.y);
  }
`,wn=`
  float randomR(vec2 p) {
    vec2 uv = floor(p) / 100. + .5;
    return texture(u_noiseTexture, fract(uv)).r;
  }
`,Tn=`
vec3 permute(vec3 x) { return mod(((x * 34.0) + 1.0) * x, 289.0); }
float snoise(vec2 v) {
  const vec4 C = vec4(0.211324865405187, 0.366025403784439,
    -0.577350269189626, 0.024390243902439);
  vec2 i = floor(v + dot(v, C.yy));
  vec2 x0 = v - i + dot(i, C.xx);
  vec2 i1;
  i1 = (x0.x > x0.y) ? vec2(1.0, 0.0) : vec2(0.0, 1.0);
  vec4 x12 = x0.xyxy + C.xxzz;
  x12.xy -= i1;
  i = mod(i, 289.0);
  vec3 p = permute(permute(i.y + vec3(0.0, i1.y, 1.0))
    + i.x + vec3(0.0, i1.x, 1.0));
  vec3 m = max(0.5 - vec3(dot(x0, x0), dot(x12.xy, x12.xy),
      dot(x12.zw, x12.zw)), 0.0);
  m = m * m;
  m = m * m;
  vec3 x = 2.0 * fract(p * C.www) - 1.0;
  vec3 h = abs(x) - 0.5;
  vec3 ox = floor(x + 0.5);
  vec3 a0 = x - ox;
  m *= 1.79284291400159 - 0.85373472095314 * (a0 * a0 + h * h);
  vec3 g;
  g.x = a0.x * x0.x + h.x * x0.y;
  g.yz = a0.yz * x12.xz + h.yz * x12.yw;
  return 130.0 * dot(m, g);
}
`,En=`
float fiberRandom(vec2 p) {
  vec2 uv = floor(p) / 100.;
  return texture(u_noiseTexture, fract(uv)).b;
}

float fiberValueNoise(vec2 st) {
  vec2 i = floor(st);
  vec2 f = fract(st);
  float a = fiberRandom(i);
  float b = fiberRandom(i + vec2(1.0, 0.0));
  float c = fiberRandom(i + vec2(0.0, 1.0));
  float d = fiberRandom(i + vec2(1.0, 1.0));
  vec2 u = f * f * (3.0 - 2.0 * f);
  float x1 = mix(a, b, u.x);
  float x2 = mix(c, d, u.x);
  return mix(x1, x2, u.y);
}

float fiberNoiseFbm(in vec2 n, vec2 seedOffset) {
  float total = 0.0, amplitude = 1.;
  for (int i = 0; i < 4; i++) {
    n = rotate(n, .7);
    total += fiberValueNoise(n + seedOffset) * amplitude;
    n *= 2.;
    amplitude *= 0.6;
  }
  return total;
}

float fiberNoise(vec2 uv, vec2 seedOffset) {
  float epsilon = 0.001;
  float n1 = fiberNoiseFbm(uv + vec2(epsilon, 0.0), seedOffset);
  float n2 = fiberNoiseFbm(uv - vec2(epsilon, 0.0), seedOffset);
  float n3 = fiberNoiseFbm(uv + vec2(0.0, epsilon), seedOffset);
  float n4 = fiberNoiseFbm(uv - vec2(0.0, epsilon), seedOffset);
  return length(vec2(n1 - n2, n3 - n4)) / (2.0 * epsilon);
}
`,Dn={maxColorCount:10},On=`#version 300 es
precision mediump float;

uniform float u_time;

uniform vec4 u_colors[${Dn.maxColorCount}];
uniform float u_colorsCount;

uniform float u_distortion;
uniform float u_swirl;
uniform float u_grainMixer;
uniform float u_grainOverlay;

in vec2 v_objectUV;
out vec4 fragColor;

${bn}
${xn}
${Cn}

float valueNoise(vec2 st) {
  vec2 i = floor(st);
  vec2 f = fract(st);
  float a = hash21(i);
  float b = hash21(i + vec2(1.0, 0.0));
  float c = hash21(i + vec2(0.0, 1.0));
  float d = hash21(i + vec2(1.0, 1.0));
  vec2 u = f * f * (3.0 - 2.0 * f);
  float x1 = mix(a, b, u.x);
  float x2 = mix(c, d, u.x);
  return mix(x1, x2, u.y);
}

float noise(vec2 n, vec2 seedOffset) {
  return valueNoise(n + seedOffset);
}

vec2 getPosition(int i, float t) {
  float a = float(i) * .37;
  float b = .6 + fract(float(i) / 3.) * .9;
  float c = .8 + fract(float(i + 1) / 4.);

  float x = sin(t * b + a);
  float y = cos(t * c + a * 1.5);

  return .5 + .5 * vec2(x, y);
}

void main() {
  vec2 uv = v_objectUV;
  uv += .5;
  vec2 grainUV = uv * 1000.;

  float grain = noise(grainUV, vec2(0.));
  float mixerGrain = .4 * u_grainMixer * (grain - .5);

  const float firstFrameOffset = 41.5;
  float t = .5 * (u_time + firstFrameOffset);

  float radius = smoothstep(0., 1., length(uv - .5));
  float center = 1. - radius;
  for (float i = 1.; i <= 2.; i++) {
    uv.x += u_distortion * center / i * sin(t + i * .4 * smoothstep(.0, 1., uv.y)) * cos(.2 * t + i * 2.4 * smoothstep(.0, 1., uv.y));
    uv.y += u_distortion * center / i * cos(t + i * 2. * smoothstep(.0, 1., uv.x));
  }

  vec2 uvRotated = uv;
  uvRotated -= vec2(.5);
  float angle = 3. * u_swirl * radius;
  uvRotated = rotate(uvRotated, -angle);
  uvRotated += vec2(.5);

  vec3 color = vec3(0.);
  float opacity = 0.;
  float totalWeight = 0.;

  for (int i = 0; i < ${Dn.maxColorCount}; i++) {
    if (i >= int(u_colorsCount)) break;

    vec2 pos = getPosition(i, t) + mixerGrain;
    vec3 colorFraction = u_colors[i].rgb * u_colors[i].a;
    float opacityFraction = u_colors[i].a;

    float dist = length(uvRotated - pos);

    dist = pow(dist, 3.5);
    float weight = 1. / (dist + 1e-3);
    color += colorFraction * weight;
    opacity += opacityFraction * weight;
    totalWeight += weight;
  }

  color /= max(1e-4, totalWeight);
  opacity /= max(1e-4, totalWeight);

  float grainOverlay = valueNoise(rotate(grainUV, 1.) + vec2(3.));
  grainOverlay = mix(grainOverlay, valueNoise(rotate(grainUV, 2.) + vec2(-1.)), .5);
  grainOverlay = pow(grainOverlay, 1.3);

  float grainOverlayV = grainOverlay * 2. - 1.;
  vec3 grainOverlayColor = vec3(step(0., grainOverlayV));
  float grainOverlayStrength = u_grainOverlay * abs(grainOverlayV);
  grainOverlayStrength = pow(grainOverlayStrength, .8);
  color = mix(color, grainOverlayColor, .35 * grainOverlayStrength);

  opacity += .5 * grainOverlayStrength;
  opacity = clamp(opacity, 0., 1.);

  fragColor = vec4(color, opacity);
}
`,kn=`#version 300 es
precision mediump float;

uniform float u_time;

uniform vec2 u_resolution;
uniform float u_pixelRatio;
uniform float u_originX;
uniform float u_originY;
uniform float u_worldWidth;
uniform float u_worldHeight;
uniform float u_fit;
uniform float u_scale;
uniform float u_rotation;
uniform float u_offsetX;
uniform float u_offsetY;

uniform float u_pxSize;
uniform vec4 u_colorBack;
uniform vec4 u_colorFront;
uniform float u_shape;
uniform float u_type;

out vec4 fragColor;

${Tn}
${bn}
${Sn}
${Cn}

float getSimplexNoise(vec2 uv, float t) {
  float noise = .5 * snoise(uv - vec2(0., .3 * t));
  noise += .5 * snoise(2. * uv + vec2(0., .32 * t));

  return noise;
}

const int bayer2x2[4] = int[4](0, 2, 3, 1);
const int bayer4x4[16] = int[16](
0, 8, 2, 10,
12, 4, 14, 6,
3, 11, 1, 9,
15, 7, 13, 5
);

const int bayer8x8[64] = int[64](
0, 32, 8, 40, 2, 34, 10, 42,
48, 16, 56, 24, 50, 18, 58, 26,
12, 44, 4, 36, 14, 46, 6, 38,
60, 28, 52, 20, 62, 30, 54, 22,
3, 35, 11, 43, 1, 33, 9, 41,
51, 19, 59, 27, 49, 17, 57, 25,
15, 47, 7, 39, 13, 45, 5, 37,
63, 31, 55, 23, 61, 29, 53, 21
);

float getBayerValue(vec2 uv, int size) {
  ivec2 pos = ivec2(fract(uv / float(size)) * float(size));
  int index = pos.y * size + pos.x;

  if (size == 2) {
    return float(bayer2x2[index]) / 4.0;
  } else if (size == 4) {
    return float(bayer4x4[index]) / 16.0;
  } else if (size == 8) {
    return float(bayer8x8[index]) / 64.0;
  }
  return 0.0;
}


void main() {
  float t = .5 * u_time;

  float pxSize = u_pxSize * u_pixelRatio;
  vec2 pxSizeUV = gl_FragCoord.xy - .5 * u_resolution;
  pxSizeUV /= pxSize;
  vec2 canvasPixelizedUV = (floor(pxSizeUV) + .5) * pxSize;
  vec2 normalizedUV = canvasPixelizedUV / u_resolution;

  vec2 ditheringNoiseUV = canvasPixelizedUV;
  vec2 shapeUV = normalizedUV;

  vec2 boxOrigin = vec2(.5 - u_originX, u_originY - .5);
  vec2 givenBoxSize = vec2(u_worldWidth, u_worldHeight);
  givenBoxSize = max(givenBoxSize, vec2(1.)) * u_pixelRatio;
  float r = u_rotation * PI / 180.;
  mat2 graphicRotation = mat2(cos(r), sin(r), -sin(r), cos(r));
  vec2 graphicOffset = vec2(-u_offsetX, u_offsetY);

  float patternBoxRatio = givenBoxSize.x / givenBoxSize.y;
  vec2 boxSize = vec2(
  (u_worldWidth == 0.) ? u_resolution.x : givenBoxSize.x,
  (u_worldHeight == 0.) ? u_resolution.y : givenBoxSize.y
  );
  
  if (u_shape > 3.5) {
    vec2 objectBoxSize = vec2(0.);
    // fit = none
    objectBoxSize.x = min(boxSize.x, boxSize.y);
    if (u_fit == 1.) { // fit = contain
      objectBoxSize.x = min(u_resolution.x, u_resolution.y);
    } else if (u_fit == 2.) { // fit = cover
      objectBoxSize.x = max(u_resolution.x, u_resolution.y);
    }
    objectBoxSize.y = objectBoxSize.x;
    vec2 objectWorldScale = u_resolution.xy / objectBoxSize;

    shapeUV *= objectWorldScale;
    shapeUV += boxOrigin * (objectWorldScale - 1.);
    shapeUV += vec2(-u_offsetX, u_offsetY);
    shapeUV /= u_scale;
    shapeUV = graphicRotation * shapeUV;
  } else {
    vec2 patternBoxSize = vec2(0.);
    // fit = none
    patternBoxSize.x = patternBoxRatio * min(boxSize.x / patternBoxRatio, boxSize.y);
    float patternWorldNoFitBoxWidth = patternBoxSize.x;
    if (u_fit == 1.) { // fit = contain
      patternBoxSize.x = patternBoxRatio * min(u_resolution.x / patternBoxRatio, u_resolution.y);
    } else if (u_fit == 2.) { // fit = cover
      patternBoxSize.x = patternBoxRatio * max(u_resolution.x / patternBoxRatio, u_resolution.y);
    }
    patternBoxSize.y = patternBoxSize.x / patternBoxRatio;
    vec2 patternWorldScale = u_resolution.xy / patternBoxSize;

    shapeUV += vec2(-u_offsetX, u_offsetY) / patternWorldScale;
    shapeUV += boxOrigin;
    shapeUV -= boxOrigin / patternWorldScale;
    shapeUV *= u_resolution.xy;
    shapeUV /= u_pixelRatio;
    if (u_fit > 0.) {
      shapeUV *= (patternWorldNoFitBoxWidth / patternBoxSize.x);
    }
    shapeUV /= u_scale;
    shapeUV = graphicRotation * shapeUV;
    shapeUV += boxOrigin / patternWorldScale;
    shapeUV -= boxOrigin;
    shapeUV += .5;
  }

  float shape = 0.;
  if (u_shape < 1.5) {
    // Simplex noise
    shapeUV *= .001;

    shape = 0.5 + 0.5 * getSimplexNoise(shapeUV, t);
    shape = smoothstep(0.3, 0.9, shape);

  } else if (u_shape < 2.5) {
    // Warp
    shapeUV *= .003;

    for (float i = 1.0; i < 6.0; i++) {
      shapeUV.x += 0.6 / i * cos(i * 2.5 * shapeUV.y + t);
      shapeUV.y += 0.6 / i * cos(i * 1.5 * shapeUV.x + t);
    }

    shape = .15 / max(0.001, abs(sin(t - shapeUV.y - shapeUV.x)));
    shape = smoothstep(0.02, 1., shape);

  } else if (u_shape < 3.5) {
    // Dots
    shapeUV *= .05;

    float stripeIdx = floor(2. * shapeUV.x / TWO_PI);
    float rand = hash11(stripeIdx * 10.);
    rand = sign(rand - .5) * pow(.1 + abs(rand), .4);
    shape = sin(shapeUV.x) * cos(shapeUV.y - 5. * rand * t);
    shape = pow(abs(shape), 6.);

  } else if (u_shape < 4.5) {
    // Sine wave
    shapeUV *= 4.;

    float wave = cos(.5 * shapeUV.x - 2. * t) * sin(1.5 * shapeUV.x + t) * (.75 + .25 * cos(3. * t));
    shape = 1. - smoothstep(-1., 1., shapeUV.y + wave);

  } else if (u_shape < 5.5) {
    // Ripple

    float dist = length(shapeUV);
    float waves = sin(pow(dist, 1.7) * 7. - 3. * t) * .5 + .5;
    shape = waves;

  } else if (u_shape < 6.5) {
    // Swirl

    float l = length(shapeUV);
    float angle = 6. * atan(shapeUV.y, shapeUV.x) + 4. * t;
    float twist = 1.2;
    float offset = 1. / pow(max(l, 1e-6), twist) + angle / TWO_PI;
    float mid = smoothstep(0., 1., pow(l, twist));
    shape = mix(0., fract(offset), mid);

  } else {
    // Sphere
    shapeUV *= 2.;

    float d = 1. - pow(length(shapeUV), 2.);
    vec3 pos = vec3(shapeUV, sqrt(max(0., d)));
    vec3 lightPos = normalize(vec3(cos(1.5 * t), .8, sin(1.25 * t)));
    shape = .5 + .5 * dot(lightPos, pos);
    shape *= step(0., d);
  }


  int type = int(floor(u_type));
  float dithering = 0.0;

  switch (type) {
    case 1: {
      dithering = step(hash21(ditheringNoiseUV), shape);
    } break;
    case 2:
    dithering = getBayerValue(pxSizeUV, 2);
    break;
    case 3:
    dithering = getBayerValue(pxSizeUV, 4);
    break;
    default :
    dithering = getBayerValue(pxSizeUV, 8);
    break;
  }

  dithering -= .5;
  float res = step(.5, shape + dithering);

  vec3 fgColor = u_colorFront.rgb * u_colorFront.a;
  float fgOpacity = u_colorFront.a;
  vec3 bgColor = u_colorBack.rgb * u_colorBack.a;
  float bgOpacity = u_colorBack.a;

  vec3 color = fgColor * res;
  float opacity = fgOpacity * res;

  color += bgColor * (1. - opacity);
  opacity += bgOpacity * (1. - opacity);

  fragColor = vec4(color, opacity);
}
`,An={simplex:1,warp:2,dots:3,wave:4,ripple:5,swirl:6,sphere:7},jn={random:1,"2x2":2,"4x4":3,"8x8":4},Mn=`#version 300 es
precision mediump float;

uniform vec2 u_resolution;
uniform float u_pixelRatio;

uniform vec4 u_colorFront;
uniform vec4 u_colorBack;

uniform sampler2D u_image;
uniform float u_imageAspectRatio;

uniform float u_contrast;
uniform float u_roughness;
uniform float u_fiber;
uniform float u_fiberSize;
uniform float u_crumples;
uniform float u_crumpleSize;
uniform float u_folds;
uniform float u_foldCount;
uniform float u_drops;
uniform float u_seed;
uniform float u_fade;

uniform sampler2D u_noiseTexture;

in vec2 v_imageUV;

out vec4 fragColor;

float getUvFrame(vec2 uv) {
  float aax = 2. * fwidth(uv.x);
  float aay = 2. * fwidth(uv.y);

  float left   = smoothstep(0., aax, uv.x);
  float right = 1. - smoothstep(1. - aax, 1., uv.x);
  float bottom = smoothstep(0., aay, uv.y);
  float top = 1. - smoothstep(1. - aay, 1., uv.y);

  return left * right * bottom * top;
}

${bn}
${xn}
${wn}
float valueNoise(vec2 st) {
  vec2 i = floor(st);
  vec2 f = fract(st);
  float a = randomR(i);
  float b = randomR(i + vec2(1.0, 0.0));
  float c = randomR(i + vec2(0.0, 1.0));
  float d = randomR(i + vec2(1.0, 1.0));
  vec2 u = f * f * (3.0 - 2.0 * f);
  float x1 = mix(a, b, u.x);
  float x2 = mix(c, d, u.x);
  return mix(x1, x2, u.y);
}
float fbm(vec2 n) {
  float total = 0.0, amplitude = .4;
  for (int i = 0; i < 3; i++) {
    total += valueNoise(n) * amplitude;
    n *= 1.99;
    amplitude *= 0.65;
  }
  return total;
}


float randomG(vec2 p) {
  vec2 uv = floor(p) / 50. + .5;
  return texture(u_noiseTexture, fract(uv)).g;
}
float roughness(vec2 p) {
  p *= .1;
  float o = 0.;
  for (float i = 0.; ++i < 4.; p *= 2.1) {
    vec4 w = vec4(floor(p), ceil(p));
    vec2 f = fract(p);
    o += mix(
    mix(randomG(w.xy), randomG(w.xw), f.y),
    mix(randomG(w.zy), randomG(w.zw), f.y),
    f.x);
    o += .2 / exp(2. * abs(sin(.2 * p.x + .5 * p.y)));
  }
  return o / 3.;
}

${En}

vec2 randomGB(vec2 p) {
  vec2 uv = floor(p) / 50. + .5;
  return texture(u_noiseTexture, fract(uv)).gb;
}
float crumpledNoise(vec2 t, float pw) {
  vec2 p = floor(t);
  float wsum = 0.;
  float cl = 0.;
  for (int y = -1; y < 2; y += 1) {
    for (int x = -1; x < 2; x += 1) {
      vec2 b = vec2(float(x), float(y));
      vec2 q = b + p;
      vec2 q2 = q - floor(q / 8.) * 8.;
      vec2 c = q + randomGB(q2);
      vec2 r = c - t;
      float w = pow(smoothstep(0., 1., 1. - abs(r.x)), pw) * pow(smoothstep(0., 1., 1. - abs(r.y)), pw);
      cl += (.5 + .5 * sin((q2.x + q2.y * 5.) * 8.)) * w;
      wsum += w;
    }
  }
  return pow(wsum != 0.0 ? cl / wsum : 0.0, .5) * 2.;
}
float crumplesShape(vec2 uv) {
  return crumpledNoise(uv * .25, 16.) * crumpledNoise(uv * .5, 2.);
}


vec2 folds(vec2 uv) {
  vec3 pp = vec3(0.);
  float l = 9.;
  for (float i = 0.; i < 15.; i++) {
    if (i >= u_foldCount) break;
    vec2 rand = randomGB(vec2(i, i * u_seed));
    float an = rand.x * TWO_PI;
    vec2 p = vec2(cos(an), sin(an)) * rand.y;
    float dist = distance(uv, p);
    l = min(l, dist);

    if (l == dist) {
      pp.xy = (uv - p.xy);
      pp.z = dist;
    }
  }
  return mix(pp.xy, vec2(0.), pow(pp.z, .25));
}

float drops(vec2 uv) {
  vec2 iDropsUV = floor(uv);
  vec2 fDropsUV = fract(uv);
  float dropsMinDist = 1.;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 neighbor = vec2(float(i), float(j));
      vec2 offset = randomGB(iDropsUV + neighbor);
      offset = .5 + .5 * sin(10. * u_seed + TWO_PI * offset);
      vec2 pos = neighbor + offset - fDropsUV;
      float dist = length(pos);
      dropsMinDist = min(dropsMinDist, dropsMinDist*dist);
    }
  }
  return 1. - smoothstep(.05, .09, pow(dropsMinDist, .5));
}

float lst(float edge0, float edge1, float x) {
  return clamp((x - edge0) / (edge1 - edge0), 0.0, 1.0);
}

void main() {

  vec2 imageUV = v_imageUV;
  vec2 patternUV = v_imageUV - .5;
  patternUV = 5. * (patternUV * vec2(u_imageAspectRatio, 1.));

  vec2 roughnessUv = 1.5 * (gl_FragCoord.xy - .5 * u_resolution) / u_pixelRatio;
  float roughness = roughness(roughnessUv + vec2(1., 0.)) - roughness(roughnessUv - vec2(1., 0.));

  vec2 crumplesUV = fract(patternUV * .02 / u_crumpleSize - u_seed) * 32.;
  float crumples = u_crumples * (crumplesShape(crumplesUV + vec2(.05, 0.)) - crumplesShape(crumplesUV));

  vec2 fiberUV = 2. / u_fiberSize * patternUV;
  float fiber = fiberNoise(fiberUV, vec2(0.));
  fiber = .5 * u_fiber * (fiber - 1.);

  vec2 normal = vec2(0.);
  vec2 normalImage = vec2(0.);

  vec2 foldsUV = patternUV * .12;
  foldsUV = rotate(foldsUV, 4. * u_seed);
  vec2 w = folds(foldsUV);
  foldsUV = rotate(foldsUV + .007 * cos(u_seed), .01 * sin(u_seed));
  vec2 w2 = folds(foldsUV);

  float drops = u_drops * drops(patternUV * 2.);

  float fade = u_fade * fbm(.17 * patternUV + 10. * u_seed);
  fade = clamp(8. * fade * fade * fade, 0., 1.);

  w = mix(w, vec2(0.), fade);
  w2 = mix(w2, vec2(0.), fade);
  crumples = mix(crumples, 0., fade);
  drops = mix(drops, 0., fade);
  fiber *= mix(1., .5, fade);
  roughness *= mix(1., .5, fade);

  normal.xy += u_folds * min(5. * u_contrast, 1.) * 4. * max(vec2(0.), w + w2);
  normalImage.xy += u_folds * 2. * w;

  normal.xy += crumples;
  normalImage.xy += 1.5 * crumples;

  normal.xy += 3. * drops;
  normalImage.xy += .2 * drops;

  normal.xy += u_roughness * 1.5 * roughness;
  normal.xy += fiber;

  normalImage += u_roughness * .75 * roughness;
  normalImage += .2 * fiber;

  vec3 lightPos = vec3(1., 2., 1.);
  float res = dot(normalize(vec3(normal, 9.5 - 9. * pow(u_contrast, .1))), normalize(lightPos));

  vec3 fgColor = u_colorFront.rgb * u_colorFront.a;
  float fgOpacity = u_colorFront.a;
  vec3 bgColor = u_colorBack.rgb * u_colorBack.a;
  float bgOpacity = u_colorBack.a;

  imageUV += .02 * normalImage;
  float frame = getUvFrame(imageUV);
  vec4 image = texture(u_image, imageUV);
  image.rgb += .6 * pow(u_contrast, .4) * (res - .7);

  frame *= image.a;

  vec3 color = fgColor * res;
  float opacity = fgOpacity * res;

  color += bgColor * (1. - opacity);
  opacity += bgOpacity * (1. - opacity);
  opacity = mix(opacity, 1., frame);

  color -= .007 * drops;

  color.rgb = mix(color, image.rgb, frame);

  fragColor = vec4(color, opacity);
}
`,Nn=`#version 300 es
precision mediump float;

uniform vec2 u_resolution;
uniform float u_pixelRatio;
uniform float u_rotation;

uniform vec4 u_colorBack;
uniform vec4 u_colorShadow;
uniform vec4 u_colorHighlight;

uniform sampler2D u_image;
uniform float u_imageAspectRatio;

uniform float u_size;
uniform float u_shadows;
uniform float u_angle;
uniform float u_stretch;
uniform float u_shape;
uniform float u_distortion;
uniform float u_highlights;
uniform float u_distortionShape;
uniform float u_shift;
uniform float u_blur;
uniform float u_edges;
uniform float u_marginLeft;
uniform float u_marginRight;
uniform float u_marginTop;
uniform float u_marginBottom;
uniform float u_grainMixer;
uniform float u_grainOverlay;

in vec2 v_imageUV;

out vec4 fragColor;

${bn}
${xn}
${Cn}

float valueNoise(vec2 st) {
  vec2 i = floor(st);
  vec2 f = fract(st);
  float a = hash21(i);
  float b = hash21(i + vec2(1.0, 0.0));
  float c = hash21(i + vec2(0.0, 1.0));
  float d = hash21(i + vec2(1.0, 1.0));
  vec2 u = f * f * (3.0 - 2.0 * f);
  float x1 = mix(a, b, u.x);
  float x2 = mix(c, d, u.x);
  return mix(x1, x2, u.y);
}

float getUvFrame(vec2 uv, float softness) {
  float aax = 2. * fwidth(uv.x);
  float aay = 2. * fwidth(uv.y);
  float left   = smoothstep(0., aax + softness, uv.x);
  float right  = 1. - smoothstep(1. - softness - aax, 1., uv.x);
  float bottom = smoothstep(0., aay + softness, uv.y);
  float top    = 1. - smoothstep(1. - softness - aay, 1., uv.y);
  return left * right * bottom * top;
}

const int MAX_RADIUS = 50;
vec4 samplePremultiplied(sampler2D tex, vec2 uv) {
  vec4 c = texture(tex, uv);
  c.rgb *= c.a;
  return c;
}
vec4 getBlur(sampler2D tex, vec2 uv, vec2 texelSize, vec2 dir, float sigma) {
  if (sigma <= .5) return texture(tex, uv);
  int radius = int(min(float(MAX_RADIUS), ceil(3.0 * sigma)));

  float twoSigma2 = 2.0 * sigma * sigma;
  float gaussianNorm = 1.0 / sqrt(TWO_PI * sigma * sigma);

  vec4 sum = samplePremultiplied(tex, uv) * gaussianNorm;
  float weightSum = gaussianNorm;

  for (int i = 1; i <= MAX_RADIUS; i++) {
    if (i > radius) break;

    float x = float(i);
    float w = exp(-(x * x) / twoSigma2) * gaussianNorm;

    vec2 offset = dir * texelSize * x;
    vec4 s1 = samplePremultiplied(tex, uv + offset);
    vec4 s2 = samplePremultiplied(tex, uv - offset);

    sum += (s1 + s2) * w;
    weightSum += 2.0 * w;
  }

  vec4 result = sum / weightSum;
  if (result.a > 0.) {
    result.rgb /= result.a;
  }

  return result;
}

vec2 rotateAspect(vec2 p, float a, float aspect) {
  p.x *= aspect;
  p = rotate(p, a);
  p.x /= aspect;
  return p;
}

float smoothFract(float x) {
  float f = fract(x);
  float w = fwidth(x);

  float edge = abs(f - 0.5) - 0.5;
  float band = smoothstep(-w, w, edge);

  return mix(f, 1.0 - f, band);
}

void main() {

  float patternRotation = -u_angle * PI / 180.;
  float patternSize = mix(200., 5., u_size);

  vec2 uv = v_imageUV;

  vec2 uvMask = gl_FragCoord.xy / u_resolution.xy;
  vec2 sw = vec2(.005);
  vec4 margins = vec4(u_marginLeft, u_marginTop, u_marginRight, u_marginBottom);
  float mask =
  smoothstep(margins[0], margins[0] + sw.x, uvMask.x + sw.x) *
  smoothstep(margins[2], margins[2] + sw.x, 1.0 - uvMask.x + sw.x) *
  smoothstep(margins[1], margins[1] + sw.y, uvMask.y + sw.y) *
  smoothstep(margins[3], margins[3] + sw.y, 1.0 - uvMask.y + sw.y);
  float maskOuter =
  smoothstep(margins[0] - sw.x, margins[0], uvMask.x + sw.x) *
  smoothstep(margins[2] - sw.x, margins[2], 1.0 - uvMask.x + sw.x) *
  smoothstep(margins[1] - sw.y, margins[1], uvMask.y + sw.y) *
  smoothstep(margins[3] - sw.y, margins[3], 1.0 - uvMask.y + sw.y);
  float maskStroke = maskOuter - mask;
  float maskInner =
  smoothstep(margins[0] - 2. * sw.x, margins[0], uvMask.x) *
  smoothstep(margins[2] - 2. * sw.x, margins[2], 1.0 - uvMask.x) *
  smoothstep(margins[1] - 2. * sw.y, margins[1], uvMask.y) *
  smoothstep(margins[3] - 2. * sw.y, margins[3], 1.0 - uvMask.y);
  float maskStrokeInner = maskInner - mask;

  uv -= .5;
  uv *= patternSize;
  uv = rotateAspect(uv, patternRotation, u_imageAspectRatio);

  float curve = 0.;
  float patternY = uv.y / u_imageAspectRatio;
  if (u_shape > 4.5) {
    // pattern
    curve = .5 + .5 * sin(.5 * PI * uv.x) * cos(.5 * PI * patternY);
  } else if (u_shape > 3.5) {
    // zigzag
    curve = 10. * abs(fract(.1 * patternY) - .5);
  } else if (u_shape > 2.5) {
    // wave
    curve = 4. * sin(.23 * patternY);
  } else if (u_shape > 1.5) {
    // lines irregular
    curve = .5 + .5 * sin(.5 * uv.x) * sin(1.7 * uv.x);
  } else {
    // lines
  }

  vec2 UvToFract = uv + curve;
  vec2 fractOrigUV = fract(uv);
  vec2 floorOrigUV = floor(uv);

  float x = smoothFract(UvToFract.x);
  float xNonSmooth = fract(UvToFract.x) + .0001;

  float highlightsWidth = 2. * max(.001, fwidth(UvToFract.x));
  highlightsWidth += 2. * maskStrokeInner;
  float highlights = smoothstep(0., highlightsWidth, xNonSmooth);
  highlights *= smoothstep(1., 1. - highlightsWidth, xNonSmooth);
  highlights = 1. - highlights;
  highlights *= u_highlights;
  highlights = clamp(highlights, 0., 1.);
  highlights *= mask;

  float shadows = pow(x, 1.3);
  float distortion = 0.;
  float fadeX = 1.;
  float frameFade = 0.;

  float aa = fwidth(xNonSmooth);
  aa = max(aa, fwidth(uv.x));
  aa = max(aa, fwidth(UvToFract.x));
  aa = max(aa, .0001);

  if (u_distortionShape == 1.) {
    distortion = -pow(1.5 * x, 3.);
    distortion += (.5 - u_shift);

    frameFade = pow(1.5 * x, 3.);
    aa = max(.2, aa);
    aa += mix(.2, 0., u_size);
    fadeX = smoothstep(0., aa, xNonSmooth) * smoothstep(1., 1. - aa, xNonSmooth);
    distortion = mix(.5, distortion, fadeX);
  } else if (u_distortionShape == 2.) {
    distortion = 2. * pow(x, 2.);
    distortion -= (.5 + u_shift);

    frameFade = pow(abs(x - .5), 4.);
    aa = max(.2, aa);
    aa += mix(.2, 0., u_size);
    fadeX = smoothstep(0., aa, xNonSmooth) * smoothstep(1., 1. - aa, xNonSmooth);
    distortion = mix(.5, distortion, fadeX);
    frameFade = mix(1., frameFade, .5 * fadeX);
  } else if (u_distortionShape == 3.) {
    distortion = pow(2. * (xNonSmooth - .5), 6.);
    distortion -= .25;
    distortion -= u_shift;

    frameFade = 1. - 2. * pow(abs(x - .4), 2.);
    aa = .15;
    aa += mix(.1, 0., u_size);
    fadeX = smoothstep(0., aa, xNonSmooth) * smoothstep(1., 1. - aa, xNonSmooth);
    frameFade = mix(1., frameFade, fadeX);

  } else if (u_distortionShape == 4.) {
    x = xNonSmooth;
    distortion = sin((x + .25) * TWO_PI);
    shadows = .5 + .5 * asin(distortion) / (.5 * PI);
    distortion *= .5;
    distortion -= u_shift;
    frameFade = .5 + .5 * sin(x * TWO_PI);
  } else if (u_distortionShape == 5.) {
    distortion -= pow(abs(x), .2) * x;
    distortion += .33;
    distortion -= 3. * u_shift;
    distortion *= .33;

    frameFade = .3 * (smoothstep(.0, 1., x));
    shadows = pow(x, 2.5);

    aa = max(.1, aa);
    aa += mix(.1, 0., u_size);
    fadeX = smoothstep(0., aa, xNonSmooth) * smoothstep(1., 1. - aa, xNonSmooth);
    distortion *= fadeX;
  }

  vec2 dudx = dFdx(v_imageUV);
  vec2 dudy = dFdy(v_imageUV);
  vec2 grainUV = v_imageUV - .5;
  grainUV *= (.8 / vec2(length(dudx), length(dudy)));
  grainUV += .5;
  float grain = valueNoise(grainUV);
  grain = smoothstep(.4, .7, grain);
  grain *= u_grainMixer;
  distortion = mix(distortion, 0., grain);

  shadows = min(shadows, 1.);
  shadows += maskStrokeInner;
  shadows *= mask;
  shadows = min(shadows, 1.);
  shadows *= pow(u_shadows, 2.);
  shadows = clamp(shadows, 0., 1.);

  distortion *= 3. * u_distortion;
  frameFade *= u_distortion;

  fractOrigUV.x += distortion;
  floorOrigUV = rotateAspect(floorOrigUV, -patternRotation, u_imageAspectRatio);
  fractOrigUV = rotateAspect(fractOrigUV, -patternRotation, u_imageAspectRatio);

  uv = (floorOrigUV + fractOrigUV) / patternSize;
  uv += pow(maskStroke, 4.);

  uv += vec2(.5);

  uv = mix(v_imageUV, uv, smoothstep(0., .7, mask));
  float blur = mix(0., 50., u_blur);
  blur = mix(0., blur, smoothstep(.5, 1., mask));

  float edgeDistortion = mix(.0, .04, u_edges);
  edgeDistortion += .06 * frameFade * u_edges;
  edgeDistortion *= mask;
  float frame = getUvFrame(uv, edgeDistortion);

  float stretch = 1. - smoothstep(0., .5, xNonSmooth) * smoothstep(1., 1. - .5, xNonSmooth);
  stretch = pow(stretch, 2.);
  stretch *= mask;
  stretch *= getUvFrame(uv, .1 + .05 * mask * frameFade);
  uv.y = mix(uv.y, .5, u_stretch * stretch);

  vec4 image = getBlur(u_image, uv, 1. / u_resolution / u_pixelRatio, vec2(0., 1.), blur);
  image.rgb *= image.a;
  vec4 backColor = u_colorBack;
  backColor.rgb *= backColor.a;
  vec4 highlightColor = u_colorHighlight;
  highlightColor.rgb *= highlightColor.a;
  vec4 shadowColor = u_colorShadow;

  vec3 color = highlightColor.rgb * highlights;
  float opacity = highlightColor.a * highlights;

  shadows = mix(shadows * shadowColor.a, 0., highlights);
  color = mix(color, shadowColor.rgb * shadowColor.a, .5 * shadows);
  color += .5 * pow(shadows, .5) * shadowColor.rgb;
  opacity += shadows;
  color = clamp(color, vec3(0.), vec3(1.));
  opacity = clamp(opacity, 0., 1.);

  color += image.rgb * (1. - opacity) * frame;
  opacity += image.a * (1. - opacity) * frame;

  color += backColor.rgb * (1. - opacity);
  opacity += backColor.a * (1. - opacity);

  float grainOverlay = valueNoise(rotate(grainUV, 1.) + vec2(3.));
  grainOverlay = mix(grainOverlay, valueNoise(rotate(grainUV, 2.) + vec2(-1.)), .5);
  grainOverlay = pow(grainOverlay, 1.3);

  float grainOverlayV = grainOverlay * 2. - 1.;
  vec3 grainOverlayColor = vec3(step(0., grainOverlayV));
  float grainOverlayStrength = u_grainOverlay * abs(grainOverlayV);
  grainOverlayStrength = pow(grainOverlayStrength, .8);
  grainOverlayStrength *= mask;
  color = mix(color, grainOverlayColor, .35 * grainOverlayStrength);

  opacity += .5 * grainOverlayStrength;
  opacity = clamp(opacity, 0., 1.);

  fragColor = vec4(color, opacity);
}
`,Pn={lines:1,linesIrregular:2,wave:3,zigzag:4,pattern:5},Fn={prism:1,lens:2,contour:3,cascade:4,flat:5},In=`#version 300 es
precision mediump float;

uniform vec2 u_resolution;
uniform float u_pixelRatio;
uniform float u_originX;
uniform float u_originY;
uniform float u_worldWidth;
uniform float u_worldHeight;
uniform float u_fit;

uniform float u_scale;
uniform float u_rotation;
uniform float u_offsetX;
uniform float u_offsetY;

uniform vec4 u_colorFront;
uniform vec4 u_colorBack;
uniform vec4 u_colorHighlight;

uniform sampler2D u_image;
uniform float u_imageAspectRatio;

uniform float u_type;
uniform float u_pxSize;
uniform bool u_originalColors;
uniform bool u_inverted;
uniform float u_colorSteps;

out vec4 fragColor;


${Cn}
${bn}

float getUvFrame(vec2 uv, vec2 pad) {
  float aa = 0.0001;

  float left   = smoothstep(-pad.x, -pad.x + aa, uv.x);
  float right  = smoothstep(1.0 + pad.x, 1.0 + pad.x - aa, uv.x);
  float bottom = smoothstep(-pad.y, -pad.y + aa, uv.y);
  float top    = smoothstep(1.0 + pad.y, 1.0 + pad.y - aa, uv.y);

  return left * right * bottom * top;
}

vec2 getImageUV(vec2 uv) {
  vec2 boxOrigin = vec2(.5 - u_originX, u_originY - .5);
  float r = u_rotation * PI / 180.;
  mat2 graphicRotation = mat2(cos(r), sin(r), -sin(r), cos(r));
  vec2 graphicOffset = vec2(-u_offsetX, u_offsetY);

  vec2 imageBoxSize;
  if (u_fit == 1.) { // contain
    imageBoxSize.x = min(u_resolution.x / u_imageAspectRatio, u_resolution.y) * u_imageAspectRatio;
  } else if (u_fit == 2.) { // cover
    imageBoxSize.x = max(u_resolution.x / u_imageAspectRatio, u_resolution.y) * u_imageAspectRatio;
  } else {
    imageBoxSize.x = min(10.0, 10.0 / u_imageAspectRatio * u_imageAspectRatio);
  }
  imageBoxSize.y = imageBoxSize.x / u_imageAspectRatio;
  vec2 imageBoxScale = u_resolution.xy / imageBoxSize;

  vec2 imageUV = uv;
  imageUV *= imageBoxScale;
  imageUV += boxOrigin * (imageBoxScale - 1.);
  imageUV += graphicOffset;
  imageUV /= u_scale;
  imageUV.x *= u_imageAspectRatio;
  imageUV = graphicRotation * imageUV;
  imageUV.x /= u_imageAspectRatio;

  imageUV += .5;
  imageUV.y = 1. - imageUV.y;

  return imageUV;
}

const int bayer2x2[4] = int[4](0, 2, 3, 1);
const int bayer4x4[16] = int[16](
0, 8, 2, 10,
12, 4, 14, 6,
3, 11, 1, 9,
15, 7, 13, 5
);

const int bayer8x8[64] = int[64](
0, 32, 8, 40, 2, 34, 10, 42,
48, 16, 56, 24, 50, 18, 58, 26,
12, 44, 4, 36, 14, 46, 6, 38,
60, 28, 52, 20, 62, 30, 54, 22,
3, 35, 11, 43, 1, 33, 9, 41,
51, 19, 59, 27, 49, 17, 57, 25,
15, 47, 7, 39, 13, 45, 5, 37,
63, 31, 55, 23, 61, 29, 53, 21
);

float getBayerValue(vec2 uv, int size) {
  ivec2 pos = ivec2(fract(uv / float(size)) * float(size));
  int index = pos.y * size + pos.x;

  if (size == 2) {
    return float(bayer2x2[index]) / 4.0;
  } else if (size == 4) {
    return float(bayer4x4[index]) / 16.0;
  } else if (size == 8) {
    return float(bayer8x8[index]) / 64.0;
  }
  return 0.0;
}


void main() {

  float pxSize = u_pxSize * u_pixelRatio;
  vec2 pxSizeUV = gl_FragCoord.xy - .5 * u_resolution;
  pxSizeUV /= pxSize;
  vec2 canvasPixelizedUV = (floor(pxSizeUV) + .5) * pxSize;
  vec2 normalizedUV = canvasPixelizedUV / u_resolution;

  vec2 imageUV = getImageUV(normalizedUV);
  vec2 ditheringNoiseUV = canvasPixelizedUV;
  vec4 image = texture(u_image, imageUV);
  float frame = getUvFrame(imageUV, pxSize / u_resolution);

  int type = int(floor(u_type));
  float dithering = 0.0;

  float lum = dot(vec3(.2126, .7152, .0722), image.rgb);
  lum = u_inverted ? (1. - lum) : lum;

  switch (type) {
    case 1: {
      dithering = step(hash21(ditheringNoiseUV), lum);
    } break;
    case 2:
    dithering = getBayerValue(pxSizeUV, 2);
    break;
    case 3:
    dithering = getBayerValue(pxSizeUV, 4);
    break;
    default :
    dithering = getBayerValue(pxSizeUV, 8);
    break;
  }

  float colorSteps = max(floor(u_colorSteps), 1.);
  vec3 color = vec3(0.0);
  float opacity = 1.;

  dithering -= .5;
  float brightness = clamp(lum + dithering / colorSteps, 0.0, 1.0);
  brightness = mix(0.0, brightness, frame);
  brightness = mix(0.0, brightness, image.a);
  float quantLum = floor(brightness * colorSteps + 0.5) / colorSteps;
  quantLum = mix(0.0, quantLum, frame);

  if (u_originalColors == true) {
    vec3 normColor = image.rgb / max(lum, 0.001);
    color = normColor * quantLum;

    float quantAlpha = floor(image.a * colorSteps + 0.5) / colorSteps;
    opacity = mix(quantLum, 1., quantAlpha);
  } else {
    vec3 fgColor = u_colorFront.rgb * u_colorFront.a;
    float fgOpacity = u_colorFront.a;
    vec3 bgColor = u_colorBack.rgb * u_colorBack.a;
    float bgOpacity = u_colorBack.a;
    vec3 hlColor = u_colorHighlight.rgb * u_colorHighlight.a;
    float hlOpacity = u_colorHighlight.a;

    fgColor = mix(fgColor, hlColor, step(1.02 - .02 * u_colorSteps, brightness));
    fgOpacity = mix(fgOpacity, hlOpacity, step(1.02 - .02 * u_colorSteps, brightness));

    color = fgColor * quantLum;
    opacity = fgOpacity * quantLum;
    color += bgColor * (1.0 - opacity);
    opacity += bgOpacity * (1.0 - opacity);
  }

  fragColor = vec4(color, opacity);
}
`,Ln=`#version 300 es
precision mediump float;

uniform sampler2D u_image;
uniform float u_imageAspectRatio;
uniform float u_spread;
uniform float u_bias;
uniform float u_angle;
uniform float u_perspective;
uniform float u_count;
uniform float u_dispersion;
uniform float u_dispersionShift;
uniform float u_dispersionColor;
uniform float u_focusCenter;
uniform float u_focusEdges;
uniform float u_swirl;
uniform float u_noise;
uniform float u_noiseFrequency;
uniform float u_noiseOffset;
uniform float u_lensBulge;
uniform float u_lensCircle;
uniform float u_grainMixer;
uniform float u_grainOverlay;
uniform float u_imageX;
uniform float u_imageY;

in vec2 v_imageUV;

out vec4 fragColor;

${bn}
${Cn}
${xn}

float valueNoise(vec2 st) {
  vec2 i = floor(st);
  vec2 f = fract(st);
  float a = hash21(i);
  float b = hash21(i + vec2(1., 0.));
  float c = hash21(i + vec2(0., 1.));
  float d = hash21(i + vec2(1., 1.));
  vec2 u = f * f * (3. - 2. * f);
  return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float getUvFrame(vec2 uv) {
  vec2 invAA = 1. / clamp(fwidth(uv), 1e-5, .02);
  vec2 lo = clamp(uv * invAA + .5, 0., 1.);
  vec2 hi = clamp((1. - uv) * invAA + .5, 0., 1.);
  return lo.x * hi.x * lo.y * hi.y;
}

vec4 sampleOverWhite(vec2 uv) {
  vec4 img = texture(u_image, uv);
  float cover = img.a * getUvFrame(uv);
  vec3 colorOverWhite = mix(vec3(1.), img.rgb, cover);
  return vec4(colorOverWhite, cover);
}

vec3 hueColor(float hue) {
  vec3 rgb = clamp(abs(mod(hue * 6. + vec3(0., 4., 2.), 6.) - 3.) - 1., 0., 1.);
  rgb = rgb * rgb * (3. - 2. * rgb);
  return rgb;
}
                                            
float boxInradius() {
  return .5 * min(u_imageAspectRatio, 1.);
}

float boxOutradius() {
  return .5 * length(vec2(u_imageAspectRatio, 1.));
}

float spreadReach() {
  return .7 * pow(u_spread, 1.3 + 2.7 * u_spread);
}

float innerCircleMask(float radius, float inradius) {
  return 1. - smoothstep(.5 * inradius, 1.1 * inradius, radius);
}

float dispersionCurve(float t, float biasPow) {
  float mirroredT = u_bias < 0. ? 1. - t : t;
  float curved = pow(mirroredT, biasPow);
  return u_bias < 0. ? 1. - curved : curved;
}

vec2 getSpread(vec2 fromCenter, float radius, vec2 warpedUV, float edgeAA, float inradius, float outradius, float reach, out float outStrength) {
  float angleRad = radians(u_angle);
  vec2 uniformDir = vec2(cos(angleRad), sin(angleRad));

  float invInradius = 1. / inradius;
  vec2 radialDir = fromCenter * invInradius;
  float maxLen = (outradius + reach) * invInradius;
  float radialLen = radius * invInradius;
  if (radialLen > maxLen) radialDir *= maxLen / radialLen;
  vec2 spreadDir = mix(uniformDir, radialDir, u_perspective);

  float bandProximity = smoothstep(inradius * .8, inradius, radius);
  float lensCircleMaxing = bandProximity * u_lensCircle * u_lensCircle * u_lensCircle;
  spreadDir = mix(spreadDir, radialDir, lensCircleMaxing);

  vec2 warpedAbs = abs(warpedUV - .5);
  float inner = mix(1., smoothstep(0., mix(inradius, outradius, u_focusCenter), radius), u_focusCenter);
  float boxDist = max(warpedAbs.x, warpedAbs.y) * 2.;
  float outer = mix(1., 1. - min(boxDist, 1.), u_focusEdges);
  float strength = inner * outer;

  strength *= mix(1., mix(.15, .03, max(-u_lensBulge, 0.)), lensCircleMaxing);

  vec2 outside = max(warpedAbs - .5, 0.);
  float margin = max(reach * length(spreadDir) * (1. - u_lensCircle), edgeAA);
  strength *= 1. - smoothstep(0., margin, length(outside));

  outStrength = strength;
  vec2 axis = spreadDir * (reach * strength);

  if (u_noise > 0.) {
    float turn = (valueNoise(fromCenter * u_noiseFrequency * 18. + u_noiseOffset * 30.) - .5) * 2. * u_noise;
    float cs = cos(turn), sn = sin(turn);
    axis = mat2(cs, -sn, sn, cs) * axis;
  }

  axis.x /= u_imageAspectRatio;
  return axis;
}

vec2 lensWarp(vec2 fromCenter, float radius, float inradius, out float bulgeFade) {
  bulgeFade = 1.;
  if (u_lensBulge == 0. && u_lensCircle <= 0.) return fromCenter;
  if (radius < 1e-5) return fromCenter;
  
  float r = radius;

  if (u_lensBulge != 0.) {
    float rn = radius / inradius;
    float bulge = abs(u_lensBulge) * (u_lensBulge > 0. ? 1.4 : 1.2);
    if (u_lensBulge > 0.) bulgeFade = 1. - smoothstep(1.45, 1.53, rn * bulge);
    float map = u_lensBulge > 0.
      ? tan(min(rn * bulge, 1.53)) / tan(bulge)
      : atan(rn * tan(bulge)) / bulge;
    float bulgeScale = map / rn;
    fromCenter *= bulgeScale;
    r *= bulgeScale;
  }

  if (u_lensCircle > 0.) {
    vec2 dir = fromCenter / max(r, 1e-5);
    vec2 halfBox = vec2(u_imageAspectRatio, 1.) * .5;
    float rBox = min(halfBox.x / max(abs(dir.x), 1e-4), halfBox.y / max(abs(dir.y), 1e-4));
    float band = inradius * mix(.03, .2, .5 * (u_lensBulge + 1.));
    float innerEdge = inradius - band;
    float over = smoothstep(0., 1., (r - innerEdge) / band);
    float g = r + (rBox - inradius) * pow(over, 14.);
    fromCenter = dir * mix(r, g, u_lensCircle);
  }

  return fromCenter;
}

void main() {
  vec2 uv = v_imageUV;

  float invAspect = 1. / u_imageAspectRatio;
  float inradius = boxInradius();
  float outradius = boxOutradius();
  float reach = spreadReach();

  vec2 fromCenter = uv - .5;
  fromCenter.x *= u_imageAspectRatio;
  float radius = length(fromCenter);

  float bulgeFade;
  vec2 warpedFromCenter = lensWarp(fromCenter, radius, inradius, bulgeFade);
  vec2 baseUV = vec2(warpedFromCenter.x * invAspect, warpedFromCenter.y) + .5;

  vec2 baseDerivative = fwidth(baseUV);
  float edgeAA = clamp(2. * max(baseDerivative.x, baseDerivative.y), .001, .02);

  float spreadStrength;
  vec2 spreadAxis = getSpread(fromCenter, radius, baseUV, edgeAA, inradius, outradius, reach, spreadStrength);

  vec2 grainUV = vec2(0.);
  if (u_grainMixer > 0. || u_grainOverlay > 0.) {
    vec2 dudx = dFdx(v_imageUV);
    vec2 dudy = dFdy(v_imageUV);
    grainUV = (v_imageUV - .5) * (.8 / vec2(length(dudx), length(dudy))) + .5;
  }

  if (u_grainMixer > 0.) {
    float grainSeed = valueNoise(grainUV);
    vec2 jit = fract(grainSeed * vec2(157.31, 113.57)) * 2. - 1.;
    spreadAxis += jit * .3 * u_grainMixer * length(spreadAxis);
  }

  float count = floor(u_count);
  int countInteger = int(count);

  float invCount = 1. / count;
  float invSpan = 1. / max(count - 1., 1.);
  float hueBase = u_dispersionColor + .5;
  float biasPower = 1. + 2. * abs(u_bias);
  vec2 tapBias = .5 - vec2(u_imageX, u_imageY);

  float centerAmount = clamp(1. - u_dispersionShift, 0., 1.);
  float edgesAmount = clamp(1. + u_dispersionShift, 0., 1.);
  float dispersion = u_dispersion * mix(edgesAmount, centerAmount, innerCircleMask(radius, inradius));
  float dispersionPower = pow(dispersion, .8);

  float warpedRadius = length(warpedFromCenter);
  float swirlAngle = u_swirl * .4 * PI * spreadStrength * u_spread * min(1., inradius / max(warpedRadius, 1e-4));

  vec3 colorSum = vec3(0.);
  vec3 weightSum = vec3(0.);
  float coverSum = 0.;

  for (int i = 0; i < ${{maxSamples:50}.maxSamples}; i++) {
    if (i >= countInteger) break;

    float layer = float(i);
    float hue = hueBase + layer * invCount;

    float spread = layer * invSpan;
    if (u_bias != 0.) spread = dispersionCurve(spread, biasPower);

    // mix(axis, -axis, spread) is axis scaled by the signed position along the fan
    float fanPos = 1. - 2. * spread;
    vec2 tapUV = baseUV + spreadAxis * fanPos - .5;

    if (u_swirl != 0.) {
      tapUV.x *= u_imageAspectRatio;
      tapUV = rotate(tapUV, swirlAngle * fanPos);
      tapUV.x *= invAspect;
    }

    vec4 tap = sampleOverWhite(tapUV + tapBias);
    vec3 weight = 1. - dispersionPower * hueColor(hue);

    colorSum += tap.rgb * weight;
    weightSum += weight;
    coverSum += tap.a;
  }

  vec3 color = colorSum / max(weightSum, 1e-4);
  float coverAvg = coverSum * invCount;

  float ground = min(color.r, min(color.g, color.b));
  float alpha = max(coverAvg, 1. - ground);
  vec3 premult = max(color - (1. - alpha), 0.);
  fragColor = vec4(premult, alpha) * bulgeFade;

  if (u_grainOverlay > 0.) {
    float grain = valueNoise(rotate(grainUV, 1.) + vec2(3.));
    grain = mix(grain, valueNoise(rotate(grainUV, 2.) + vec2(-1.)), .5);
    grain = pow(grain, 1.3);
    float grainV = grain * 2. - 1.;
    float grainStrength = pow(u_grainOverlay * abs(grainV), .8) * fragColor.a;
    fragColor.rgb = mix(fragColor.rgb, vec3(step(0., grainV)) * fragColor.a, .35 * grainStrength);
  }
}
`,Rn=`#version 300 es
precision mediump float;

uniform float u_rotation;

uniform float u_time;

uniform vec4 u_colorFront;
uniform vec4 u_colorBack;
uniform float u_radius;
uniform float u_contrast;

uniform sampler2D u_image;
uniform float u_imageAspectRatio;

uniform float u_size;
uniform float u_grainMixer;
uniform float u_grainOverlay;
uniform float u_grainSize;
uniform float u_grid;
uniform bool u_originalColors;
uniform bool u_inverted;
uniform float u_type;

in vec2 v_imageUV;

out vec4 fragColor;

${bn}
${xn}
${Cn}

float valueNoise(vec2 st) {
  vec2 i = floor(st);
  vec2 f = fract(st);
  float a = hash21(i);
  float b = hash21(i + vec2(1.0, 0.0));
  float c = hash21(i + vec2(0.0, 1.0));
  float d = hash21(i + vec2(1.0, 1.0));
  vec2 u = f * f * (3.0 - 2.0 * f);
  float x1 = mix(a, b, u.x);
  float x2 = mix(c, d, u.x);
  return mix(x1, x2, u.y);
}

float lst(float edge0, float edge1, float x) {
  return clamp((x - edge0) / (edge1 - edge0), 0.0, 1.0);
}

float sst(float edge0, float edge1, float x) {
  return smoothstep(edge0, edge1, x);
}

float getCircle(vec2 uv, float r, float baseR) {
  r = mix(.25 * baseR, 0., r);
  float d = length(uv - .5);
  float aa = fwidth(d);
  return 1. - smoothstep(r - aa, r + aa, d);
}

float getCell(vec2 uv) {
  float insideX = step(0.0, uv.x) * (1.0 - step(1.0, uv.x));
  float insideY = step(0.0, uv.y) * (1.0 - step(1.0, uv.y));
  return insideX * insideY;
}

float getCircleWithHole(vec2 uv, float r, float baseR) {
  float cell = getCell(uv);

  r = mix(.75 * baseR, 0., r);
  float rMod = mod(r, .5);

  float d = length(uv - .5);
  float aa = fwidth(d);
  float circle = 1. - smoothstep(rMod - aa, rMod + aa, d);
  if (r < .5) {
    return circle;
  } else {
    return cell - circle;
  }
}

float getGooeyBall(vec2 uv, float r, float baseR) {
  float d = length(uv - .5);
  float sizeRadius = .3;
  if (u_grid == 1.) {
    sizeRadius = .42;
  }
  sizeRadius = mix(sizeRadius * baseR, 0., r);
  d = 1. - sst(0., sizeRadius, d);

  d = pow(d, 2. + baseR);
  return d;
}

float getSoftBall(vec2 uv, float r, float baseR) {
  float d = length(uv - .5);
  float sizeRadius = clamp(baseR, 0., 1.);
  sizeRadius = mix(.5 * sizeRadius, 0., r);
  d = 1. - lst(0., sizeRadius, d);
  float powRadius = 1. - lst(0., 2., baseR);
  d = pow(d, 4. + 3. * powRadius);
  return d;
}

float getUvFrame(vec2 uv, vec2 pad) {
  float aa = 0.0001;

  float left   = smoothstep(-pad.x, -pad.x + aa, uv.x);
  float right  = smoothstep(1.0 + pad.x, 1.0 + pad.x - aa, uv.x);
  float bottom = smoothstep(-pad.y, -pad.y + aa, uv.y);
  float top    = smoothstep(1.0 + pad.y, 1.0 + pad.y - aa, uv.y);

  return left * right * bottom * top;
}

float sigmoid(float x, float k) {
  return 1.0 / (1.0 + exp(-k * (x - 0.5)));
}

float getLumAtPx(vec2 uv, float contrast) {
  vec4 tex = texture(u_image, uv);
  vec3 color = vec3(
  sigmoid(tex.r, contrast),
  sigmoid(tex.g, contrast),
  sigmoid(tex.b, contrast)
  );
  float lum = dot(vec3(0.2126, 0.7152, 0.0722), color);
  lum = mix(1., lum, tex.a);
  lum = u_inverted ? (1. - lum) : lum;
  return lum;
}

float getLumBall(vec2 p, vec2 pad, vec2 inCellOffset, float contrast, float baseR, float stepSize, out vec4 ballColor) {
  p += inCellOffset;
  vec2 uv_i = floor(p);
  vec2 uv_f = fract(p);
  vec2 samplingUV = (uv_i + .5 - inCellOffset) * pad + vec2(.5);
  float outOfFrame = getUvFrame(samplingUV, pad * stepSize);

  float lum = getLumAtPx(samplingUV, contrast);
  ballColor = texture(u_image, samplingUV);
  ballColor.rgb *= ballColor.a;
  ballColor *= outOfFrame;

  float ball = 0.;
  if (u_type == 0.) {
    // classic
    ball = getCircle(uv_f, lum, baseR);
  } else if (u_type == 1.) {
    // gooey
    ball = getGooeyBall(uv_f, lum, baseR);
  } else if (u_type == 2.) {
    // holes
    ball = getCircleWithHole(uv_f, lum, baseR);
  } else if (u_type == 3.) {
    // soft
    ball = getSoftBall(uv_f, lum, baseR);
  }

  return ball * outOfFrame;
}


void main() {

  float stepMultiplier = 1.;
  if (u_type == 0.) {
    // classic
    stepMultiplier = 2.;
  } else if (u_type == 1. || u_type == 3.) {
    // gooey & soft
    stepMultiplier = 6.;
  }

  float cellsPerSide = mix(300., 7., pow(u_size, .7));
  cellsPerSide /= stepMultiplier;
  float cellSizeY = 1. / cellsPerSide;
  vec2 pad = cellSizeY * vec2(1. / u_imageAspectRatio, 1.);
  if (u_type == 1. && u_grid == 1.) {
    // gooey diagonal grid works differently
    pad *= .7;
  }

  vec2 uv = v_imageUV;
  uv -= vec2(.5);
  uv /= pad;

  float contrast = mix(0., 15., pow(u_contrast, 1.5));
  float baseRadius = u_radius;
  if (u_originalColors == true) {
    contrast = mix(.1, 4., pow(u_contrast, 2.));
    baseRadius = 2. * pow(.5 * u_radius, .3);
  }

  float totalShape = 0.;
  vec3 totalColor = vec3(0.);
  float totalOpacity = 0.;

  vec4 ballColor;
  float shape;
  float stepSize = 1. / stepMultiplier;
  for (float x = -0.5; x < 0.5; x += stepSize) {
    for (float y = -0.5; y < 0.5; y += stepSize) {
      vec2 offset = vec2(x, y);

      if (u_grid == 1.) {
        float rowIndex = floor((y + .5) / stepSize);
        float colIndex = floor((x + .5) / stepSize);
        if (stepSize == 1.) {
          rowIndex = floor(uv.y + y + 1.);
          if (u_type == 1.) {
            colIndex = floor(uv.x + x + 1.);
          }
        }
        if (u_type == 1.) {
          if (mod(rowIndex + colIndex, 2.) == 1.) {
            continue;
          }
        } else {
          if (mod(rowIndex, 2.) == 1.) {
            offset.x += .5 * stepSize;
          }
        }
      }

      shape = getLumBall(uv, pad, offset, contrast, baseRadius, stepSize, ballColor);
      totalColor   += ballColor.rgb * shape;
      totalShape   += shape;
      totalOpacity += shape;
    }
  }

  const float eps = 1e-4;

  totalColor /= max(totalShape, eps);
  totalOpacity /= max(totalShape, eps);

  float finalShape = 0.;
  if (u_type == 0.) {
    finalShape = min(1., totalShape);
  } else if (u_type == 1.) {
    float aa = fwidth(totalShape);
    float th = .5;
    finalShape = smoothstep(th - aa, th + aa, totalShape);
  } else if (u_type == 2.) {
    finalShape = min(1., totalShape);
  } else if (u_type == 3.) {
    finalShape = totalShape;
  }

  vec2 grainSize = mix(2000., 200., u_grainSize) * vec2(1., 1. / u_imageAspectRatio);
  vec2 grainUV = v_imageUV - .5;
  grainUV *= grainSize;
  grainUV += .5;
  float grain = valueNoise(grainUV);
  grain = smoothstep(.55, .7 + .2 * u_grainMixer, grain);
  grain *= u_grainMixer;
  finalShape = mix(finalShape, 0., grain);

  vec3 color = vec3(0.);
  float opacity = 0.;

  if (u_originalColors == true) {
    color = totalColor * finalShape;
    opacity = totalOpacity * finalShape;

    vec3 bgColor = u_colorBack.rgb * u_colorBack.a;
    color = color + bgColor * (1. - opacity);
    opacity = opacity + u_colorBack.a * (1. - opacity);
  } else {
    vec3 fgColor = u_colorFront.rgb * u_colorFront.a;
    float fgOpacity = u_colorFront.a;
    vec3 bgColor = u_colorBack.rgb * u_colorBack.a;
    float bgOpacity = u_colorBack.a;

    color = fgColor * finalShape;
    opacity = fgOpacity * finalShape;
    color += bgColor * (1. - opacity);
    opacity += bgOpacity * (1. - opacity);
  }

  float grainOverlay = valueNoise(rotate(grainUV, 1.) + vec2(3.));
  grainOverlay = mix(grainOverlay, valueNoise(rotate(grainUV, 2.) + vec2(-1.)), .5);
  grainOverlay = pow(grainOverlay, 1.3);

  float grainOverlayV = grainOverlay * 2. - 1.;
  vec3 grainOverlayColor = vec3(step(0., grainOverlayV));
  float grainOverlayStrength = u_grainOverlay * abs(grainOverlayV);
  grainOverlayStrength = pow(grainOverlayStrength, .8);
  color = mix(color, grainOverlayColor, .5 * grainOverlayStrength);

  opacity += .5 * grainOverlayStrength;
  opacity = clamp(opacity, 0., 1.);

  fragColor = vec4(color, opacity);
}
`,zn={classic:0,gooey:1,holes:2,soft:3},Bn={square:0,hex:1};function L(e){if(Array.isArray(e))return e.length===4?e:e.length===3?[...e,1]:Kn;if(typeof e!=`string`)return Kn;let t,n,r,i=1;if(e.startsWith(`#`))[t,n,r,i]=Vn(e);else if(e.startsWith(`rgb`)){let a=Hn(e);if(a===null)return Kn;[t,n,r,i]=a}else if(e.startsWith(`hsl`)){let a=Un(e);if(a===null)return Kn;[t,n,r,i]=Wn(a)}else return console.error(`Unsupported color format`,e),Kn;return[Gn(t,0,1),Gn(n,0,1),Gn(r,0,1),Gn(i,0,1)]}function Vn(e){return e=e.replace(/^#/,``),(e.length===3||e.length===4)&&(e=e.split(``).map(e=>e+e).join(``)),e.length===6&&(e+=`ff`),/^[0-9a-f]{8}$/i.test(e)?[parseInt(e.slice(0,2),16)/255,parseInt(e.slice(2,4),16)/255,parseInt(e.slice(4,6),16)/255,parseInt(e.slice(6,8),16)/255]:(console.warn(`Invalid hex color`),Kn)}function Hn(e){let t=e.match(/^rgba?\s*\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*(?:,\s*([0-9.]+))?\s*\)$/i);return t?[parseInt(t[1]??`0`)/255,parseInt(t[2]??`0`)/255,parseInt(t[3]??`0`)/255,t[4]===void 0?1:parseFloat(t[4])]:null}function Un(e){let t=e.match(/^hsla?\s*\(\s*(\d+)\s*,\s*(\d+)%\s*,\s*(\d+)%\s*(?:,\s*([0-9.]+))?\s*\)$/i);return t?[parseInt(t[1]??`0`),parseInt(t[2]??`0`),parseInt(t[3]??`0`),t[4]===void 0?1:parseFloat(t[4])]:null}function Wn(e){let[t,n,r,i]=e,a=t/360,o=n/100,s=r/100,c,l,u;if(n===0)c=l=u=s;else{let e=(e,t,n)=>(n<0&&(n+=1),n>1&&--n,n<1/6?e+(t-e)*6*n:n<1/2?t:n<2/3?e+(t-e)*(2/3-n)*6:e),t=s<.5?s*(1+o):s+o-s*o,n=2*s-t;c=e(n,t,a+1/3),l=e(n,t,a),u=e(n,t,a-1/3)}return[c,l,u,i]}var Gn=(e,t,n)=>Math.min(Math.max(e,t),n),Kn=[.5,.5,.5,1];function qn(){if(typeof window>`u`)return;let e=new Image;return e.src=Jn,e}var Jn=`data:image/png;base64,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`;function Yn(e){let t=N.useRef(void 0),n=N.useCallback(t=>{let n=e.map(e=>{if(e!=null){if(typeof e==`function`){let n=e,r=n(t);return typeof r==`function`?r:()=>{n(null)}}return e.current=t,()=>{e.current=null}}});return()=>{n.forEach(e=>e?.())}},e);return N.useMemo(()=>e.every(e=>e==null)?null:e=>{t.current&&=(t.current(),void 0),e!=null&&(t.current=n(e))},e)}function Xn(e){if(e.naturalWidth<1024&&e.naturalHeight<1024){if(e.naturalWidth<1||e.naturalHeight<1)return;let t=e.naturalWidth/e.naturalHeight;e.width=Math.round(t>1?1024*t:1024),e.height=Math.round(t>1?1024:1024/t)}}async function Zn(e){let t={},n=[],r=e=>{try{return e.startsWith(`/`)||new URL(e),!0}catch{return!1}},i=e=>{try{return!e.startsWith(`/`)&&new URL(e,window.location.origin).origin!==window.location.origin}catch{return!1}};return Object.entries(e).forEach(([e,a])=>{if(typeof a==`string`){let o=a||`data:image/gif;base64,R0lGODlhAQABAAAAACH5BAEKAAEALAAAAAABAAEAAAICTAEAOw==`;if(!r(o)){console.warn(`Uniform "${e}" has invalid URL "${o}". Skipping image loading.`);return}let s=new Promise((n,r)=>{let a=new Image;i(o)&&(a.crossOrigin=`anonymous`),a.onload=()=>{Xn(a),t[e]=a,n()},a.onerror=()=>{console.error(`Could not set uniforms. Failed to load image at ${o}`),r()},a.src=o});n.push(s)}else if(a instanceof HTMLImageElement){let r=a.decode().then(()=>{Xn(a),t[e]=a});n.push(r)}else t[e]=a}),await Promise.all(n),t}var R=(0,N.forwardRef)(function({fragmentShader:e,uniforms:t,webGlContextAttributes:n,speed:r=0,frame:i=0,width:a,height:o,minPixelRatio:s,maxPixelCount:c,mipmaps:l,style:u,...d},f){let[p,m]=(0,N.useState)(!1),h=(0,N.useRef)(null),g=(0,N.useRef)(null),_=(0,N.useRef)(n);(0,N.useEffect)(()=>((async()=>{let n=await Zn(t);h.current&&!g.current&&(g.current=new fn(h.current,e,n,_.current,r,i,s,c,l),m(!0))})(),()=>{g.current?.dispose(),g.current=null}),[e]),(0,N.useEffect)(()=>{let e=!1;return(async()=>{let n=await Zn(t);e||g.current?.setUniforms(n)})(),()=>{e=!0}},[t,p]),(0,N.useEffect)(()=>{g.current?.setSpeed(r)},[r,p]),(0,N.useEffect)(()=>{g.current?.setMaxPixelCount(c)},[c,p]),(0,N.useEffect)(()=>{g.current?.setMinPixelRatio(s)},[s,p]),(0,N.useEffect)(()=>{g.current?.setFrame(i)},[i,p]);let v=Yn([h,f]);return(0,P.jsx)(`div`,{ref:v,style:a!==void 0||o!==void 0?{width:typeof a==`string`&&isNaN(+a)===!1?+a:a,height:typeof o==`string`&&isNaN(+o)===!1?+o:o,...u}:u,...d})});R.displayName=`ShaderMount`;function Qn(e,t){if(Object.keys(e).length!==Object.keys(t).length)return!1;for(let n in e){if(n===`colors`){let n=Array.isArray(e.colors),r=Array.isArray(t.colors);if(!n||!r){if(Object.is(e.colors,t.colors)===!1)return!1;continue}if(e.colors?.length!==t.colors?.length||!e.colors?.every((e,n)=>e===t.colors?.[n]))return!1;continue}if(Object.is(e[n],t[n])===!1)return!1}return!0}var z={name:`Default`,params:{...I,speed:1,frame:0,colors:[`#e0eaff`,`#241d9a`,`#f75092`,`#9f50d3`],distortion:.8,swirl:.1,grainMixer:0,grainOverlay:0}};({...I}),{...I},{...I};var $n=(0,N.memo)(function({speed:e=z.params.speed,frame:t=z.params.frame,colors:n=z.params.colors,distortion:r=z.params.distortion,swirl:i=z.params.swirl,grainMixer:a=z.params.grainMixer,grainOverlay:o=z.params.grainOverlay,fit:s=z.params.fit,rotation:c=z.params.rotation,scale:l=z.params.scale,originX:u=z.params.originX,originY:d=z.params.originY,offsetX:f=z.params.offsetX,offsetY:p=z.params.offsetY,worldWidth:m=z.params.worldWidth,worldHeight:h=z.params.worldHeight,...g}){let _={u_colors:n.map(L),u_colorsCount:n.length,u_distortion:r,u_swirl:i,u_grainMixer:a,u_grainOverlay:o,u_fit:yn[s],u_rotation:c,u_scale:l,u_offsetX:f,u_offsetY:p,u_originX:u,u_originY:d,u_worldWidth:m,u_worldHeight:h};return(0,P.jsx)(R,{...g,speed:e,frame:t,fragmentShader:On,uniforms:_})},Qn),B={name:`Default`,params:{...vn,speed:1,frame:0,scale:.6,colorBack:`#000000`,colorFront:`#00b2ff`,shape:`sphere`,type:`4x4`,size:2}};({...vn}),{...vn},{...I},{...I},{...I};var er=(0,N.memo)(function({speed:e=B.params.speed,frame:t=B.params.frame,colorBack:n=B.params.colorBack,colorFront:r=B.params.colorFront,shape:i=B.params.shape,type:a=B.params.type,pxSize:o,size:s=o===void 0?B.params.size:o,fit:c=B.params.fit,scale:l=B.params.scale,rotation:u=B.params.rotation,originX:d=B.params.originX,originY:f=B.params.originY,offsetX:p=B.params.offsetX,offsetY:m=B.params.offsetY,worldWidth:h=B.params.worldWidth,worldHeight:g=B.params.worldHeight,..._}){let v={u_colorBack:L(n),u_colorFront:L(r),u_shape:An[i],u_type:jn[a],u_pxSize:s,u_fit:yn[c],u_scale:l,u_rotation:u,u_offsetX:p,u_offsetY:m,u_originX:d,u_originY:f,u_worldWidth:h,u_worldHeight:g};return(0,P.jsx)(R,{..._,speed:e,frame:t,fragmentShader:kn,uniforms:v})}),V={name:`Default`,params:{...I,fit:`cover`,scale:.6,speed:0,frame:0,colorFront:`#9fadbc`,colorBack:`#ffffff`,contrast:.3,roughness:.4,fiber:.3,fiberSize:.2,crumples:.3,crumpleSize:.35,folds:.65,foldCount:5,fade:0,drops:.2,seed:5.8}};({...I}),{...I},{...I};var tr=(0,N.memo)(function({speed:e=V.params.speed,frame:t=V.params.frame,colorFront:n=V.params.colorFront,colorBack:r=V.params.colorBack,image:i=``,contrast:a=V.params.contrast,roughness:o=V.params.roughness,fiber:s=V.params.fiber,crumples:c=V.params.crumples,folds:l=V.params.folds,drops:u=V.params.drops,seed:d=V.params.seed,fiberScale:f,fiberSize:p=f===void 0?V.params.fiberSize:.2/f,crumplesScale:m,crumpleSize:h=m===void 0?V.params.crumpleSize:.2/m,blur:g,fade:_=g===void 0?V.params.fade:g,foldsNumber:v,foldCount:y=v===void 0?V.params.foldCount:v,fit:b=V.params.fit,scale:x=V.params.scale,rotation:S=V.params.rotation,originX:C=V.params.originX,originY:w=V.params.originY,offsetX:T=V.params.offsetX,offsetY:E=V.params.offsetY,worldWidth:D=V.params.worldWidth,worldHeight:O=V.params.worldHeight,...k}){let A=typeof window<`u`&&{u_noiseTexture:qn()},ee={u_image:i,u_colorFront:L(n),u_colorBack:L(r),u_contrast:a,u_roughness:o,u_fiber:s,u_fiberSize:p,u_crumples:c,u_crumpleSize:h,u_foldCount:y,u_folds:l,u_fade:_,u_drops:u,u_seed:d,...A,u_fit:yn[b],u_scale:x,u_rotation:S,u_offsetX:T,u_offsetY:E,u_originX:C,u_originY:w,u_worldWidth:D,u_worldHeight:O};return(0,P.jsx)(R,{...k,speed:e,frame:t,fragmentShader:Mn,mipmaps:[`u_image`],uniforms:ee})},Qn),H={name:`Default`,params:{...I,fit:`cover`,speed:0,frame:0,colorBack:`#00000000`,colorShadow:`#000000`,colorHighlight:`#ffffff`,shadows:.25,size:.5,angle:0,distortionShape:`prism`,highlights:.1,shape:`lines`,distortion:.5,shift:0,blur:0,edges:.25,stretch:0,margin:0,marginLeft:0,marginRight:0,marginTop:0,marginBottom:0,grainMixer:0,grainOverlay:0}};({...I}),{...I},{...I};var nr=(0,N.memo)(function({speed:e=H.params.speed,frame:t=H.params.frame,colorBack:n=H.params.colorBack,colorShadow:r=H.params.colorShadow,colorHighlight:i=H.params.colorHighlight,image:a=``,shadows:o=H.params.shadows,angle:s=H.params.angle,distortion:c=H.params.distortion,distortionShape:l=H.params.distortionShape,highlights:u=H.params.highlights,shape:d=H.params.shape,shift:f=H.params.shift,blur:p=H.params.blur,edges:m=H.params.edges,margin:h,marginLeft:g=h??H.params.marginLeft,marginRight:_=h??H.params.marginRight,marginTop:v=h??H.params.marginTop,marginBottom:y=h??H.params.marginBottom,grainMixer:b=H.params.grainMixer,grainOverlay:x=H.params.grainOverlay,stretch:S=H.params.stretch,count:C,size:w=C===void 0?H.params.size:(1/(C*1.6))**(1/6)/.7-.5,fit:T=H.params.fit,scale:E=H.params.scale,rotation:D=H.params.rotation,originX:O=H.params.originX,originY:k=H.params.originY,offsetX:A=H.params.offsetX,offsetY:ee=H.params.offsetY,worldWidth:te=H.params.worldWidth,worldHeight:ne=H.params.worldHeight,...re}){let ie={u_image:a,u_colorBack:L(n),u_colorShadow:L(r),u_colorHighlight:L(i),u_shadows:o,u_size:w,u_angle:s,u_distortion:c,u_shift:f,u_blur:p,u_edges:m,u_stretch:S,u_distortionShape:Fn[l],u_highlights:u,u_shape:Pn[d],u_marginLeft:g,u_marginRight:_,u_marginTop:v,u_marginBottom:y,u_grainMixer:b,u_grainOverlay:x,u_fit:yn[T],u_scale:E,u_rotation:D,u_offsetX:A,u_offsetY:ee,u_originX:O,u_originY:k,u_worldWidth:te,u_worldHeight:ne};return(0,P.jsx)(R,{...re,speed:e,frame:t,fragmentShader:Nn,mipmaps:[`u_image`],uniforms:ie})}),U={name:`Default`,params:{...I,fit:`cover`,speed:0,frame:0,colorFront:`#94ffaf`,colorBack:`#000c38`,colorHighlight:`#eaff94`,type:`8x8`,size:2,colorSteps:2,originalColors:!1,inverted:!1}};({...I}),{...I},{...I};var rr=(0,N.memo)(function({speed:e=U.params.speed,frame:t=U.params.frame,colorFront:n=U.params.colorFront,colorBack:r=U.params.colorBack,colorHighlight:i=U.params.colorHighlight,image:a=``,type:o=U.params.type,colorSteps:s=U.params.colorSteps,originalColors:c=U.params.originalColors,inverted:l=U.params.inverted,pxSize:u,size:d=u===void 0?U.params.size:u,fit:f=U.params.fit,scale:p=U.params.scale,rotation:m=U.params.rotation,originX:h=U.params.originX,originY:g=U.params.originY,offsetX:_=U.params.offsetX,offsetY:v=U.params.offsetY,worldWidth:y=U.params.worldWidth,worldHeight:b=U.params.worldHeight,...x}){let S={u_image:a,u_colorFront:L(n),u_colorBack:L(r),u_colorHighlight:L(i),u_type:jn[o],u_pxSize:d,u_colorSteps:s,u_originalColors:c,u_inverted:l,u_fit:yn[f],u_rotation:m,u_scale:p,u_offsetX:_,u_offsetY:v,u_originX:h,u_originY:g,u_worldWidth:y,u_worldHeight:b};return(0,P.jsx)(R,{...x,speed:e,frame:t,fragmentShader:In,uniforms:S})},Qn),W={name:`Default`,params:{...I,scale:1,fit:`contain`,speed:0,frame:0,spread:.6,bias:1,angle:0,perspective:.1,count:35,dispersion:1,dispersionShift:0,dispersionColor:.6,focusCenter:.8,focusEdges:1,swirl:.35,noise:0,noiseFrequency:.25,noiseOffset:0,lensBulge:0,lensCircle:0,grainMixer:0,grainOverlay:0,imageX:0,imageY:0}};({...I}),{...I},{...I};var ir=(0,N.memo)(function({speed:e=W.params.speed,frame:t=W.params.frame,image:n=``,spread:r=W.params.spread,bias:i=W.params.bias,angle:a=W.params.angle,perspective:o=W.params.perspective,count:s=W.params.count,dispersion:c=W.params.dispersion,dispersionShift:l=W.params.dispersionShift,dispersionColor:u=W.params.dispersionColor,focusCenter:d=W.params.focusCenter,focusEdges:f=W.params.focusEdges,swirl:p=W.params.swirl,noise:m=W.params.noise,noiseFrequency:h=W.params.noiseFrequency,noiseOffset:g=W.params.noiseOffset,lensBulge:_=W.params.lensBulge,lensCircle:v=W.params.lensCircle,grainMixer:y=W.params.grainMixer,grainOverlay:b=W.params.grainOverlay,imageX:x=W.params.imageX,imageY:S=W.params.imageY,fit:C=W.params.fit,scale:w=W.params.scale,rotation:T=W.params.rotation,originX:E=W.params.originX,originY:D=W.params.originY,offsetX:O=W.params.offsetX,offsetY:k=W.params.offsetY,worldWidth:A=W.params.worldWidth,worldHeight:ee=W.params.worldHeight,...te}){let ne={u_image:n,u_spread:r,u_bias:i,u_angle:a,u_perspective:o,u_count:s,u_dispersion:c,u_dispersionShift:l,u_dispersionColor:u,u_focusCenter:d,u_focusEdges:f,u_swirl:p,u_noise:m,u_noiseFrequency:h,u_noiseOffset:g,u_lensBulge:_,u_lensCircle:v,u_grainMixer:y,u_grainOverlay:b,u_imageX:x,u_imageY:S,u_fit:yn[C],u_rotation:T,u_scale:w,u_offsetX:O,u_offsetY:k,u_originX:E,u_originY:D,u_worldWidth:A,u_worldHeight:ee};return(0,P.jsx)(R,{...te,speed:e,frame:t,fragmentShader:Ln,mipmaps:[`u_image`],uniforms:ne})},Qn),G={name:`Default`,params:{...I,fit:`cover`,speed:0,frame:0,colorBack:`#f2f1e8`,colorFront:`#2b2b2b`,size:.5,radius:1.25,contrast:.4,originalColors:!1,inverted:!1,grainMixer:.2,grainOverlay:.2,grainSize:.5,grid:`hex`,type:`gooey`}};({...I}),{...I},{...I};var ar=(0,N.memo)(function({speed:e=G.params.speed,frame:t=G.params.frame,colorFront:n=G.params.colorFront,colorBack:r=G.params.colorBack,image:i=``,size:a=G.params.size,radius:o=G.params.radius,contrast:s=G.params.contrast,originalColors:c=G.params.originalColors,inverted:l=G.params.inverted,grainMixer:u=G.params.grainMixer,grainOverlay:d=G.params.grainOverlay,grainSize:f=G.params.grainSize,grid:p=G.params.grid,type:m=G.params.type,fit:h=G.params.fit,scale:g=G.params.scale,rotation:_=G.params.rotation,originX:v=G.params.originX,originY:y=G.params.originY,offsetX:b=G.params.offsetX,offsetY:x=G.params.offsetY,worldWidth:S=G.params.worldWidth,worldHeight:C=G.params.worldHeight,...w}){let T={u_image:i,u_colorFront:L(n),u_colorBack:L(r),u_size:a,u_radius:o,u_contrast:s,u_originalColors:c,u_inverted:l,u_grainMixer:u,u_grainOverlay:d,u_grainSize:f,u_grid:Bn[p],u_type:zn[m],u_fit:yn[h],u_rotation:_,u_scale:g,u_offsetX:b,u_offsetY:x,u_originX:v,u_originY:y,u_worldWidth:S,u_worldHeight:C};return(0,P.jsx)(R,{...w,speed:e,frame:t,fragmentShader:Rn,uniforms:T})},Qn),or=4,sr=128,cr=(e,t)=>{let n=255,r=0;for(let i of e)n=Math.min(n,i[t]),r=Math.max(r,i[t]);return r-n},lr=e=>{if(e.colors.length<2)return null;let t={r:cr(e.colors,`r`),g:cr(e.colors,`g`),b:cr(e.colors,`b`)},n=Object.keys(t).reduce((e,n)=>t[n]>t[e]?n:e,`r`),r=[...e.colors].sort((e,t)=>e[n]-t[n]),i=e.weight/2,a=0,o=1;for(let e=0;e<r.length-1&&(a+=r[e].weight,o=e+1,!(a>=i));e+=1);let s=r.slice(0,o),c=r.slice(o);return[{colors:s,weight:s.reduce((e,t)=>e+t.weight,0)},{colors:c,weight:c.reduce((e,t)=>e+t.weight,0)}]},ur=e=>{let t=e.colors.reduce((e,t)=>({r:e.r+t.r*t.weight,g:e.g+t.g*t.weight,b:e.b+t.b*t.weight}),{r:0,g:0,b:0});return{r:Math.round(t.r/e.weight),g:Math.round(t.g/e.weight),b:Math.round(t.b/e.weight),weight:e.weight}},dr=({r:e,g:t,b:n})=>`#${e.toString(16).padStart(2,`0`)}${t.toString(16).padStart(2,`0`)}${n.toString(16).padStart(2,`0`)}`,fr=(e,t=5)=>{if(t<=0)return[];let n=new Map;for(let t=0;t<e.length;t+=4){if(e[t+3]<sr)continue;let r=e[t],i=e[t+1],a=e[t+2],o=r>>or<<8|i>>or<<4|a>>or,s=n.get(o);s?(s.r+=r,s.g+=i,s.b+=a,s.weight+=1):n.set(o,{r,g:i,b:a,weight:1})}let r=[...n.values()].map(e=>({r:Math.round(e.r/e.weight),g:Math.round(e.g/e.weight),b:Math.round(e.b/e.weight),weight:e.weight}));if(r.length===0)return[];let i=[{colors:r,weight:r.reduce((e,t)=>e+t.weight,0)}];for(;i.length<Math.min(t,r.length);){let e=-1,t=-1;for(let n=0;n<i.length;n+=1){let r=i[n];if(r.colors.length<2)continue;let a=Math.max(cr(r.colors,`r`),cr(r.colors,`g`),cr(r.colors,`b`))*Math.sqrt(r.weight);a>t&&(t=a,e=n)}if(e<0)break;let n=lr(i[e]);if(!n)break;i.splice(e,1,...n)}return i.map(ur).sort((e,t)=>t.weight-e.weight).map(dr)},pr=(e,{silent:t=!1}={})=>new Promise(n=>{let r=new Image;r.crossOrigin=`Anonymous`,r.onload=()=>{let e=document.createElement(`canvas`),i=e.getContext(`2d`);if(!i){n(null);return}e.width=50,e.height=50;try{i.imageSmoothingEnabled=!0,i.imageSmoothingQuality=`high`,i.drawImage(r,0,0,50,50),n(i.getImageData(0,0,50,50).data)}catch(e){t||console.warn(`Failed to read image pixels for color extraction`,e),n(null)}},r.onerror=e=>{t||console.warn(`Failed to load image for color extraction`,e),n(null)},r.src=e}),mr=128,hr=.04,gr=.025,_r=8,vr=.06,yr=(e,t,n)=>{let r=Math.max(0,Math.min(1,(n-e)/(t-e)));return r*r*(3-2*r)},br=e=>{let t=new Map;for(let n=0;n<e.length;n+=4){if(e[n+3]<mr)continue;let i=r({r:e[n],g:e[n+1],b:e[n+2]}),a=`${Math.round(i.L/hr)}:${Math.round(i.a/gr)}:${Math.round(i.b/gr)}`,o=t.get(a);o?(o.L+=i.L,o.a+=i.a,o.b+=i.b,o.weight+=1):t.set(a,{...i,weight:1})}return[...t.values()].map(e=>({L:e.L/e.weight,a:e.a/e.weight,b:e.b/e.weight,weight:e.weight}))},xr=(e,t)=>{let n=[],r=e.reduce((e,t)=>t.weight>e.weight?t:e,e[0]);for(n.push(r);n.length<t;){let t=null,r=0;for(let i of e){let e=Math.min(...n.map(e=>u(i,e))),a=i.weight*e*e;a>r&&(r=a,t=i)}if(!t)break;n.push(t)}let i=[];for(let t=0;t<_r;t+=1){let t=n.map(()=>({L:0,a:0,b:0,weight:0}));for(let r of e){let e=0,i=1/0;n.forEach((t,n)=>{let a=u(r,t);a<i&&(i=a,e=n)});let a=t[e];a.L+=r.L*r.weight,a.a+=r.a*r.weight,a.b+=r.b*r.weight,a.weight+=r.weight}i=t.filter(e=>e.weight>0).map(e=>({L:e.L/e.weight,a:e.a/e.weight,b:e.b/e.weight,weight:e.weight})),n.splice(0,n.length,...i)}return i},Sr=(e,t)=>{let n=e.weight/t,r=Math.sqrt(n)*(.1+.9*yr(.004,.03,n)),i=.2+.8*yr(.02,.13,Math.hypot(e.a,e.b)),a=.25+.75*Math.max(0,1-((e.L-.62)/.42)**2);return r*i*a},Cr=({r:e,g:t,b:n})=>`#${[e,t,n].map(e=>Math.round(e).toString(16).padStart(2,`0`)).join(``)}`,wr=(e,t)=>{if(t<=0)return[];let n=br(e);if(n.length===0)return[];let r=xr(n,Math.min(n.length,Math.max(t+3,8))),i=r.reduce((e,t)=>e+t.weight,0),a=r.map(e=>({cluster:e,score:Sr(e,i)})).sort((e,t)=>t.score-e.score),o=[];for(let{cluster:e}of a){if(o.length>=t)break;o.every(t=>u(t,e)>=vr)&&o.push(e)}return o.map(e=>Cr(d(e)))},Tr=async(e,t=5)=>{let n=await pr(e);return n?wr(n,t):[]},Er=async(e,t=5)=>{let n=await pr(e);return n?fr(n,t):[]},Dr=(e,t,n)=>{let r=e.setUniformValues;if(n&&typeof r==`function`){r(t);return}e.setUniforms(t)},Or=Object.freeze({antialias:!1,depth:!1}),kr=e=>(t=>{if(e.current=t,t)return()=>{e.current=null;let n=t.paperShaderMount?.canvasElement;if(!n)return;let r=n.getContext(`webgl2`);queueMicrotask(()=>{!r||n.isConnected||r.isContextLost()||r.getExtension(`WEBGL_lose_context`)?.loseContext()})}}),Ar=921600,jr=.12,Mr=300,K=e=>Math.min(1,Math.max(0,e/255)),Nr=e=>Math.min(2,Math.max(0,e)),Pr=e=>Math.min(1,Math.max(0,e)),Fr=(e,t,n)=>e+(t-e)*n,Ir=(e,t,n,r,i)=>(K(e)*.22+K(t)*.18+K(n)*.22+K(r)*.28+K(i)*.1)**.55,Lr=(e,t,n)=>Math.max(n*.84,Pr((e-t)*7)),Rr=(e,t)=>Pr(e*.42+t*.85),zr=(e,t)=>Math.max(e,t),Br=(e,t,n)=>n?Rr(e,t):Pr(e),Vr=(e,t,n,r)=>Nr(r?e*jr:Fr(e,t,n)),Hr=(e,t,n)=>{let r=e[0]??t.secondaryColor;if(n===`cover-only`){let t=e[1]??r,n=e[2]??t;return{ditheringBack:n,ditheringFront:r,mesh:[r,t,n,e[3]??r,e[4]??t,e[5]??n]}}let i=e[1]??t.primaryColor,a=e[2]??r,o=e[3]??i;return{ditheringBack:t.backgroundColor,ditheringFront:r,mesh:[r,i,a,o,t.backgroundColor,t.accentColor]}},Ur=N.memo(({theme:e,coverUrl:t,audioPower:n,audioBands:r,staticMode:i,paused:a,tuning:o,blendMs:s=0,blendProgress:c})=>{let l=(0,N.useRef)(null),u=(0,N.useRef)(null),d=(0,N.useMemo)(()=>kr(l),[]),f=(0,N.useMemo)(()=>kr(u),[]),p=(0,N.useRef)(null),m=(0,N.useRef)(null),h=(0,N.useRef)(a),g=(0,N.useRef)(+!a),[_,v]=(0,N.useState)([]),y=o??me,b=y.displayMode!==`mesh`,x=y.displayMode!==`dithering`;h.current=a;let S=Ot();(0,N.useEffect)(()=>{let e=!0;return t?(Er(t,6).then(t=>{e&&(v(t),S())}),()=>{e=!1}):(v([]),S(),()=>{e=!1})},[t,S]);let C=(0,N.useMemo)(()=>Hr(_,e,y.colorSource),[_,e,y.colorSource]),w=Ft([e.backgroundColor,C.ditheringBack,C.ditheringFront,...C.mesh],s,c),[T,E,D]=w,O=(0,N.useMemo)(()=>({ditheringBack:E,ditheringFront:D,mesh:w.slice(3)}),[w,E,D]);return(0,N.useEffect)(()=>{let e=l.current?.paperShaderMount,t=u.current?.paperShaderMount;if(i){e?.setSpeed(0),t?.setSpeed(0);return}let a=0,o=new WeakMap,s=(e,t,n)=>{let r=o.get(e);r||(r={},o.set(e,r)),r[t]!==n&&(r[t]=n,e.style[t]=n)},c=0,d=0,f=0,_=0,v=0,b=0,S=null,C=(e,t)=>Fr(Vr(e,t,_,!0),Vr(e,t,_,!1),g.current),w=e=>{a=requestAnimationFrame(w);let t=h.current,i=S===null?0:1-Math.exp((S-e)/Mr);S=e,g.current=Fr(g.current,+!t,i);let o=t?0:K(n.get()),T=t?0:K(r.bass.get()),E=t?0:Ir(r.bass.get(),r.lowMid.get(),r.mid.get(),r.vocal.get(),r.treble.get()),D=t?0:K(Math.max(r.mid.get(),r.vocal.get()));c=Fr(c,o,.12),d=Fr(d,T,.16),f=Fr(f,D,.13),b=y.enhancedBeatResponse?Lr(E,v,b):0,v=E;let O=!t&&Ue()&&We(Pe.latentPulse)>0?Rr(E,zr(He.get(),Be.get())):Br(E,b,y.enhancedBeatResponse);_=Fr(_,O,O>_?.42:.14);let k=l.current?.paperShaderMount,A=u.current?.paperShaderMount;if(k){let e=C(y.ditheringSpeed,y.ditheringAudioSpeed);k.setSpeed(e),Dr(k,{u_pxSize:Math.max(.5,y.ditheringSize-d*y.ditheringSize*.34)},e!==0)}if(A){let e=C(y.meshSpeed,y.meshAudioSpeed);A.setSpeed(e),Dr(A,{u_distortion:y.meshDistortion+c*.62,u_swirl:y.meshSwirl+f*.38},e!==0)}p.current&&(s(p.current,`opacity`,x?`${Math.min(1,y.ditheringOpacity+d*.25)}`:`1`),s(p.current,`transform`,`scale(${1.015+d*.025})`)),m.current&&(s(m.current,`filter`,`saturate(${1.04+f*.34}) brightness(${.94+c*.16})`),s(m.current,`transform`,`scale(${1.025+c*.018})`))};return a=requestAnimationFrame(w),()=>cancelAnimationFrame(a)},[r,n,x,i,y]),(0,P.jsxs)(`div`,{className:`absolute inset-0 z-0 overflow-hidden`,style:{backgroundColor:T,pointerEvents:`none`},children:[x&&(0,P.jsx)(`div`,{ref:m,className:`absolute inset-0`,style:{transform:`scale(1.025)`,transformOrigin:`center`},children:(0,P.jsx)($n,{ref:f,width:`100%`,height:`100%`,colors:O.mesh,distortion:y.meshDistortion,swirl:y.meshSwirl,grainMixer:0,grainOverlay:.01,speed:i?0:y.meshSpeed,minPixelRatio:1,maxPixelCount:Ar,webGlContextAttributes:Or,style:{width:`100%`,height:`100%`}})}),b&&(0,P.jsx)(`div`,{ref:p,className:`absolute inset-0`,style:{mixBlendMode:x?`soft-light`:`normal`,opacity:x?y.ditheringOpacity:1,transform:`scale(1.015)`,transformOrigin:`center`},children:(0,P.jsx)(er,{ref:d,width:`100%`,height:`100%`,colorBack:O.ditheringBack,colorFront:O.ditheringFront,shape:`warp`,type:`4x4`,size:y.ditheringSize,speed:i?0:y.ditheringSpeed,minPixelRatio:1,maxPixelCount:Ar,webGlContextAttributes:Or,style:{width:`100%`,height:`100%`}})}),y.overlayEnabled&&y.overlayOpacity>0&&(0,P.jsx)(`div`,{className:`absolute inset-0`,style:{backgroundColor:T,opacity:y.overlayOpacity}})]})}),Wr={id:`bg-latent`,titleKey:`options.latentBackgroundSettings`},Gr={id:`bg-latent-dithering`,titleKey:`options.latentDitheringGroup`},Kr={id:`bg-latent-mesh`,titleKey:`options.latentMeshGroup`},qr=e=>e.toFixed(1),Jr=e=>e.toFixed(2),Yr=({t:e,tuning:t,onTuningChange:n,onSliderPointerDown:r,onSliderCommit:i})=>{let o={onDragStart:r,onDragEnd:i};return(0,P.jsxs)(P.Fragment,{children:[(0,P.jsxs)(b,{def:Wr,children:[(0,P.jsx)(a,{label:e(`options.latentDisplayMode`),children:(0,P.jsx)(D,{value:t.displayMode,options:[{value:`dithering`,label:e(`options.latentDisplayDithering`)},{value:`mesh`,label:e(`options.latentDisplayMesh`)},{value:`both`,label:e(`options.latentDisplayBoth`)}],onChange:e=>n?.({displayMode:e})})}),(0,P.jsx)(a,{label:e(`options.latentColorSource`),children:(0,P.jsx)(D,{value:t.colorSource,options:[{value:`cover-theme`,label:e(`options.latentColorSourceCoverTheme`)},{value:`cover-only`,label:e(`options.latentColorSourceCoverOnly`)}],onChange:e=>n?.({colorSource:e})})}),(0,P.jsx)(S,{label:e(`options.latentDynamicOnlyInPlayer`),note:e(`options.latentDynamicOnlyInPlayerDesc`),checked:t.dynamicOnlyInPlayer,onChange:e=>n?.({dynamicOnlyInPlayer:e})}),(0,P.jsx)(S,{label:e(`options.latentEnhancedBeatResponse`),note:e(`options.latentEnhancedBeatResponseDesc`),checked:t.enhancedBeatResponse,onChange:e=>n?.({enhancedBeatResponse:e})}),(0,P.jsx)(S,{label:e(`options.nomandBackgroundOverlay`),note:e(`options.nomandBackgroundOverlayDesc`),checked:t.overlayEnabled,onChange:e=>n?.({overlayEnabled:e})}),(0,P.jsx)(c,{when:t.overlayEnabled,children:(0,P.jsx)(E,{...o,sub:!0,label:e(`options.nomandBackgroundOverlayOpacity`),value:t.overlayOpacity,min:0,max:1,step:.05,format:w,onChange:e=>n?.({overlayOpacity:e})})})]}),(0,P.jsxs)(b,{def:Gr,children:[(0,P.jsx)(E,{...o,label:e(`options.latentBaseSpeed`),value:t.ditheringSpeed,min:0,max:2,step:.1,format:qr,onChange:e=>n?.({ditheringSpeed:e})}),(0,P.jsx)(E,{...o,label:e(`options.latentAudioSpeed`),value:t.ditheringAudioSpeed,min:0,max:2,step:.1,format:qr,onChange:e=>n?.({ditheringAudioSpeed:e})}),(0,P.jsx)(E,{...o,label:e(`options.latentDitheringSize`),value:t.ditheringSize,min:.5,max:8,step:.25,format:Jr,onChange:e=>n?.({ditheringSize:e})}),(0,P.jsx)(E,{...o,label:e(`options.latentDitheringOpacity`),value:t.ditheringOpacity,min:0,max:1,step:.05,format:w,onChange:e=>n?.({ditheringOpacity:e})})]}),(0,P.jsxs)(b,{def:Kr,children:[(0,P.jsx)(E,{...o,label:e(`options.latentBaseSpeed`),value:t.meshSpeed,min:0,max:2,step:.1,format:qr,onChange:e=>n?.({meshSpeed:e})}),(0,P.jsx)(E,{...o,label:e(`options.latentAudioSpeed`),value:t.meshAudioSpeed,min:0,max:2,step:.1,format:qr,onChange:e=>n?.({meshAudioSpeed:e})}),(0,P.jsx)(E,{...o,label:e(`options.latentMeshDistortion`),value:t.meshDistortion,min:0,max:2,step:.05,format:Jr,onChange:e=>n?.({meshDistortion:e})}),(0,P.jsx)(E,{...o,label:e(`options.latentMeshSwirl`),value:t.meshSwirl,min:0,max:1,step:.05,format:Jr,onChange:e=>n?.({meshSwirl:e})})]})]})},Xr=e({default:()=>ti}),Zr=[`dithering`,`mesh`,`both`],Qr={dithering:`options.latentDisplayDithering`,mesh:`options.latentDisplayMesh`,both:`options.latentDisplayBoth`},$r=[`cover-theme`,`cover-only`],ei={"cover-theme":`options.latentColorSourceCoverTheme`,"cover-only":`options.latentColorSourceCoverOnly`},ti=St({mode:`latent`,order:35,labelKey:`options.visualizerBackgroundModeLatent`,labelFallback:`Latent`,glyph:(0,P.jsxs)(P.Fragment,{children:[(0,P.jsx)(`path`,{d:`M4.5 7.5h.01M9 7.5h.01M13.5 7.5h.01M18 7.5h.01`,strokeWidth:`2.2`,opacity:`0.55`}),(0,P.jsx)(`path`,{d:`M3 15c3-3.5 6-3.5 9 0s6 3.5 9 0`})]}),command:{title:`Background: Latent`,description:`Switch background to cover-colored audio-reactive shaders`,keywords:[`latent`,`latent background`,`shader background`,`隐现`,`隐现背景`,`音频响应背景`]},beatEffects:[{id:Pe.latentPulse,nameKey:`options.beatEffect_latentPulse`,descKey:`options.beatEffect_latentPulseDesc`,source:`beats`,retired:!0}],render:({config:e,theme:t,coverUrl:n,audioPower:r,audioBands:i,staticMode:a,paused:o,blendMs:s,blendProgress:c})=>(0,P.jsx)(Ur,{theme:t,coverUrl:n,audioPower:r,audioBands:i,staticMode:a,paused:o,tuning:e?.latent?.tuning,blendMs:s,blendProgress:c}),renderSettingsPanel:({config:e,actions:t,...n})=>(0,P.jsx)(Yr,{...n,tuning:e?.latent?.tuning??me,onTuningChange:t?.latent?.onTuningChange}),renderQuickControls:({config:e,actions:t,t:n})=>{let r=e?.latent?.tuning??me,i=n(Qr[r.displayMode]),a=n(ei[r.colorSource]);return(0,P.jsxs)(P.Fragment,{children:[(0,P.jsx)(Ee,{label:i,title:`${n(`options.latentDisplayMode`)}: ${i}`,onClick:()=>t?.latent?.onTuningChange?.({displayMode:ye(Zr,r.displayMode)})}),(0,P.jsx)(Ee,{label:a,title:`${n(`options.latentColorSource`)}: ${a}`,onClick:()=>t?.latent?.onTuningChange?.({colorSource:ye($r,r.colorSource)})}),(0,P.jsx)(Se,{active:r.overlayEnabled,label:n(`options.nomandBackgroundOverlay`),onToggle:()=>t?.latent?.onTuningChange?.({overlayEnabled:!r.overlayEnabled}),children:(0,P.jsx)(_t,{size:14})})]})},resetSettings:e=>e?.latent?.onResetTuning?.()});function ni(){return(ni=Object.assign||function(e){for(var t=1;t<arguments.length;t++){var n=arguments[t];for(var r in n)Object.prototype.hasOwnProperty.call(n,r)&&(e[r]=n[r])}return e}).apply(this,arguments)}function ri(e,t){if(e==null)return{};var n,r,i={},a=Object.keys(e);for(r=0;r<a.length;r++)t.indexOf(n=a[r])>=0||(i[n]=e[n]);return i}function ii(e){var t=(0,N.useRef)(e),n=(0,N.useRef)(function(e){t.current&&t.current(e)});return t.current=e,n.current}var ai=function(e,t,n){return t===void 0&&(t=0),n===void 0&&(n=1),e>n?n:e<t?t:e},oi=function(e){return`touches`in e},si=function(e){return e&&e.ownerDocument.defaultView||self},ci=function(e,t,n){var r=e.getBoundingClientRect(),i=oi(t)?function(e,t){for(var n=0;n<e.length;n++)if(e[n].identifier===t)return e[n];return e[0]}(t.touches,n):t;return{left:ai((i.pageX-(r.left+si(e).pageXOffset))/r.width),top:ai((i.pageY-(r.top+si(e).pageYOffset))/r.height)}},li=function(e){!oi(e)&&e.preventDefault()},ui=N.memo(function(e){var t=e.onMove,n=e.onKey,r=e.onEnd,i=ri(e,[`onMove`,`onKey`,`onEnd`]),a=(0,N.useRef)(null),o=ii(t),s=ii(n),c=ii(r),l=(0,N.useRef)(null),u=(0,N.useRef)(!1),d=(0,N.useMemo)(function(){var e=function(e){li(e),(oi(e)?e.touches.length>0:e.buttons>0)&&a.current?o(ci(a.current,e,l.current)):(n(!1),c())},t=function(){n(!1),c()};function n(n){var r=u.current,i=si(a.current),o=n?i.addEventListener:i.removeEventListener;o(r?`touchmove`:`mousemove`,e),o(r?`touchend`:`mouseup`,t)}return[function(e){var t=e.nativeEvent,r=a.current;if(r&&(li(t),!function(e,t){return t&&!oi(e)}(t,u.current)&&r)){if(oi(t)){u.current=!0;var i=t.changedTouches||[];i.length&&(l.current=i[0].identifier)}r.focus(),o(ci(r,t,l.current)),n(!0)}},function(e){var t=e.which||e.keyCode;t<37||t>40||(e.preventDefault(),s({left:t===39?.05:t===37?-.05:0,top:t===40?.05:t===38?-.05:0}))},function(e){var t=e.which||e.keyCode;t>=37&&t<=40&&c()},n]},[s,o,c]),f=d[0],p=d[1],m=d[2],h=d[3];return(0,N.useEffect)(function(){return h},[h]),N.createElement(`div`,ni({},i,{onTouchStart:f,onMouseDown:f,className:`react-colorful__interactive`,ref:a,onKeyDown:p,onKeyUp:m,tabIndex:0,role:`slider`}))}),di=function(e){return e.filter(Boolean).join(` `)},fi=function(e){var t=e.color,n=e.left,r=e.top,i=r===void 0?.5:r,a=di([`react-colorful__pointer`,e.className]);return N.createElement(`div`,{className:a,style:{top:100*i+`%`,left:100*n+`%`}},N.createElement(`div`,{className:`react-colorful__pointer-fill`,style:{backgroundColor:t}}))},q=function(e,t,n){return t===void 0&&(t=0),n===void 0&&(n=10**t),Math.round(n*e)/n},pi=function(e){return xi(mi(e))},mi=function(e){return e[0]===`#`&&(e=e.substring(1)),e.length<6?{r:parseInt(e[0]+e[0],16),g:parseInt(e[1]+e[1],16),b:parseInt(e[2]+e[2],16),a:e.length===4?q(parseInt(e[3]+e[3],16)/255,2):1}:{r:parseInt(e.substring(0,2),16),g:parseInt(e.substring(2,4),16),b:parseInt(e.substring(4,6),16),a:e.length===8?q(parseInt(e.substring(6,8),16)/255,2):1}},hi=function(e){return bi(vi(e))},gi=function(e){var t=e.s,n=e.v,r=e.a,i=(200-t)*n/100;return{h:q(e.h),s:q(i>0&&i<200?t*n/100/(i<=100?i:200-i)*100:0),l:q(i/2),a:q(r,2)}},_i=function(e){var t=gi(e);return`hsl(`+t.h+`, `+t.s+`%, `+t.l+`%)`},vi=function(e){var t=e.h,n=e.s,r=e.v,i=e.a;t=t/360*6,n/=100,r/=100;var a=Math.floor(t),o=r*(1-n),s=r*(1-(t-a)*n),c=r*(1-(1-t+a)*n),l=a%6;return{r:q(255*[r,s,o,o,c,r][l]),g:q(255*[c,r,r,s,o,o][l]),b:q(255*[o,o,c,r,r,s][l]),a:q(i,2)}},yi=function(e){var t=e.toString(16);return t.length<2?`0`+t:t},bi=function(e){var t=e.r,n=e.g,r=e.b,i=e.a,a=i<1?yi(q(255*i)):``;return`#`+yi(t)+yi(n)+yi(r)+a},xi=function(e){var t=e.r,n=e.g,r=e.b,i=e.a,a=Math.max(t,n,r),o=a-Math.min(t,n,r),s=o?a===t?(n-r)/o:a===n?2+(r-t)/o:4+(t-n)/o:0;return{h:60*(s<0?s+6:s),s:a?o/a*100:0,v:a/255*100,a:i}},Si=N.memo(function(e){var t=e.hue,n=e.onChange,r=e.onChangeEnd,i=di([`react-colorful__hue`,e.className]);return N.createElement(`div`,{className:i},N.createElement(ui,{onMove:function(e){n({h:360*e.left})},onKey:function(e){n({h:ai(t+360*e.left,0,360)})},onEnd:r,"aria-label":`Hue`,"aria-valuenow":q(t),"aria-valuemax":`360`,"aria-valuemin":`0`},N.createElement(fi,{className:`react-colorful__hue-pointer`,left:t/360,color:_i({h:t,s:100,v:100,a:1})})))}),Ci=N.memo(function(e){var t=e.hsva,n=e.onChange,r=e.onChangeEnd,i={backgroundColor:_i({h:t.h,s:100,v:100,a:1})};return N.createElement(`div`,{className:`react-colorful__saturation`,style:i},N.createElement(ui,{onMove:function(e){n({s:100*e.left,v:100-100*e.top})},onKey:function(e){n({s:ai(t.s+100*e.left,0,100),v:ai(t.v-100*e.top,0,100)})},onEnd:r,"aria-label":`Color`,"aria-valuetext":`Saturation `+q(t.s)+`%, Brightness `+q(t.v)+`%`},N.createElement(fi,{className:`react-colorful__saturation-pointer`,top:1-t.v/100,left:t.s/100,color:_i(t)})))}),wi=function(e,t){if(e===t)return!0;for(var n in e)if(e[n]!==t[n])return!1;return!0},Ti=function(e,t){return e.toLowerCase()===t.toLowerCase()||wi(mi(e),mi(t))};function Ei(e,t,n,r){var i=ii(n),a=ii(r),o=(0,N.useState)(function(){return e.toHsva(t)}),s=o[0],c=o[1],l=(0,N.useRef)({color:t,hsva:s}),u=(0,N.useRef)(!1);return(0,N.useEffect)(function(){if(!e.equal(t,l.current.color)){var n=e.toHsva(t);l.current={hsva:n,color:t},c(n),u.current=!1}},[t,e]),(0,N.useEffect)(function(){var t;wi(s,l.current.hsva)||e.equal(t=e.fromHsva(s),l.current.color)||(l.current={hsva:s,color:t},i(t),u.current=!0)},[s,e,i]),[s,(0,N.useCallback)(function(e){c(function(t){return Object.assign({},t,e)})},[]),(0,N.useCallback)(function(){u.current&&(u.current=!1,a(l.current.color))},[a])]}var Di=typeof window<`u`?N.useLayoutEffect:N.useEffect,Oi=function(){return typeof __webpack_nonce__<`u`?__webpack_nonce__:void 0},ki=new WeakMap,Ai=function(e){Di(function(){var t=e.current;if(typeof document<`u`&&t){var n=t.getRootNode?t.getRootNode():t.ownerDocument,r=n&&(`head`in n||`host`in n)?n:t.ownerDocument;if(!ki.has(r)){var i=`head`in r?r.head:r,a=(i.ownerDocument||document).createElement(`style`);a.innerHTML=`.react-colorful{position:relative;display:flex;flex-direction:column;width:200px;height:200px;-webkit-user-select:none;-moz-user-select:none;-ms-user-select:none;user-select:none;cursor:default}.react-colorful__saturation{position:relative;flex-grow:1;border-color:transparent;border-bottom:12px solid #000;border-radius:8px 8px 0 0;background-image:linear-gradient(0deg,#000,transparent),linear-gradient(90deg,#fff,hsla(0,0%,100%,0))}.react-colorful__alpha-gradient,.react-colorful__pointer-fill{content:"";position:absolute;left:0;top:0;right:0;bottom:0;pointer-events:none;border-radius:inherit}.react-colorful__alpha-gradient,.react-colorful__saturation{box-shadow:inset 0 0 0 1px rgba(0,0,0,.05)}.react-colorful__alpha,.react-colorful__hue{position:relative;height:24px}.react-colorful__hue{background:linear-gradient(90deg,red 0,#ff0 17%,#0f0 33%,#0ff 50%,#00f 67%,#f0f 83%,red)}.react-colorful__last-control{border-radius:0 0 8px 8px}.react-colorful__interactive{position:absolute;left:0;top:0;right:0;bottom:0;border-radius:inherit;outline:none;touch-action:none}.react-colorful__pointer{position:absolute;z-index:1;box-sizing:border-box;width:28px;height:28px;transform:translate(-50%,-50%);background-color:#fff;border:2px solid #fff;border-radius:50%;box-shadow:0 2px 4px rgba(0,0,0,.2)}.react-colorful__interactive:focus .react-colorful__pointer{transform:translate(-50%,-50%) scale(1.1)}.react-colorful__alpha,.react-colorful__alpha-pointer{background-color:#fff;background-image:url('data:image/svg+xml;charset=utf-8,<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" fill-opacity=".05"><path d="M8 0h8v8H8zM0 8h8v8H0z"/></svg>')}.react-colorful__saturation-pointer{z-index:3}.react-colorful__hue-pointer{z-index:2}`;var o=Oi();o&&a.setAttribute(`nonce`,o),ki.set(r,a),i.appendChild(a)}}},[])},ji=function(e){var t=e.className,n=e.colorModel,r=e.color,i=r===void 0?n.defaultColor:r,a=e.onChange,o=e.onChangeEnd,s=ri(e,[`className`,`colorModel`,`color`,`onChange`,`onChangeEnd`]),c=(0,N.useRef)(null);Ai(c);var l=Ei(n,i,a,o),u=l[0],d=l[1],f=l[2],p=di([`react-colorful`,t]);return N.createElement(`div`,ni({},s,{ref:c,className:p}),N.createElement(Ci,{hsva:u,onChange:d,onChangeEnd:f}),N.createElement(Si,{hue:u.h,onChange:d,onChangeEnd:f,className:`react-colorful__last-control`}))},Mi={defaultColor:`000`,toHsva:pi,fromHsva:function(e){return hi({h:e.h,s:e.s,v:e.v,a:1})},equal:Ti},Ni=function(e){return N.createElement(ji,ni({},e,{colorModel:Mi}))},Pi={id:`bg-monet-source`,titleKey:`options.monetGroupBackgroundSource`},Fi={id:`bg-monet-layout`,titleKey:`options.monetGroupLayoutPosition`},Ii={id:`bg-monet-filters`,titleKey:`options.monetGroupFiltersPostProcessing`},Li={id:`bg-monet-tint`,titleKey:`options.monetGroupColorTintWash`},Ri=(e,t,n,r)=>Number.isFinite(e)?Math.min(n,Math.max(t,e)):r,zi=e=>{let t=e.trim().replace(/^#/,``);return/^[0-9a-fA-F]{6}$/.test(t)?`#${t.toLowerCase()}`:null},Bi=e=>(0,P.jsx)(`span`,{className:`absolute inset-0`,style:{backgroundImage:e===`full-overlay`?`linear-gradient(var(--st-t3), var(--st-t3))`:`linear-gradient(90deg, var(--st-t3) 30%, transparent 62%)`}}),Vi=({t:e,tuning:t=j,onTuningChange:n,monetBackgroundImage:r,onUploadMonetBackgroundImage:i,onClearMonetBackgroundImage:o,isLoadingMonetBackgroundImage:s=!1,onSliderPointerDown:l,onSliderCommit:u})=>{let d=(0,N.useRef)(null),[f,p]=(0,N.useState)(null),m={backgroundSource:t.backgroundSource??j.backgroundSource,backgroundLayout:t.backgroundLayout??j.backgroundLayout,backgroundBlurPx:Ri(t.backgroundBlurPx??j.backgroundBlurPx,0,60,j.backgroundBlurPx),backgroundOverlayOpacity:Ri(t.backgroundOverlayOpacity??j.backgroundOverlayOpacity,0,1,j.backgroundOverlayOpacity),backgroundGrayscale:Ri(t.backgroundGrayscale??j.backgroundGrayscale,0,1,j.backgroundGrayscale),backgroundSaturation:Ri(t.backgroundSaturation??j.backgroundSaturation,0,2,j.backgroundSaturation),backgroundWash:Ri(t.backgroundWash??j.backgroundWash,0,1,j.backgroundWash),backgroundHalfPaneOffsetX:Ri(t.backgroundHalfPaneOffsetX??j.backgroundHalfPaneOffsetX,-40,40,j.backgroundHalfPaneOffsetX),backgroundWashColorMode:t.backgroundWashColorMode??j.backgroundWashColorMode,backgroundWashCustomColor:zi(t.backgroundWashCustomColor)??j.backgroundWashCustomColor,backgroundDriftEnabled:t.backgroundDriftEnabled??j.backgroundDriftEnabled,backgroundDriftStrength:Ri(t.backgroundDriftStrength??j.backgroundDriftStrength,0,1,j.backgroundDriftStrength),backgroundStreaksEnabled:t.backgroundStreaksEnabled??j.backgroundStreaksEnabled},g={onDragStart:l,onDragEnd:u},_=async t=>{let r=Array.from(t.target.files??[]);if(t.target.value=``,p(null),!r.length||!i)return;let a=await i(r);a.ok?(n?.({backgroundSource:`uploaded-global`}),p(r[0].name)):p(a.error||e(`options.monetUploadBackground`))};return(0,P.jsxs)(P.Fragment,{children:[(0,P.jsxs)(b,{def:Pi,children:[(0,P.jsx)(a,{label:e(`options.monetBackgroundSource`),children:(0,P.jsx)(D,{value:m.backgroundSource,options:[{value:`cover-derived`,label:e(`options.monetBackgroundSourceCover`)},{value:`uploaded-global`,label:e(`options.monetBackgroundSourceUploaded`),disabled:!r&&!s}],onChange:e=>n?.({backgroundSource:e})})}),(0,P.jsxs)(a,{label:e(`options.monetUploadBackground`),hint:f||r?.name||`-`,children:[(0,P.jsx)(y,{icon:xe,onClick:()=>d.current?.click(),disabled:s||!i,children:e(`options.monetUploadBackground`)}),(0,P.jsx)(y,{icon:Oe,onClick:()=>void o?.(),disabled:!r||!o,children:e(`options.monetClearBackground`)}),(0,P.jsx)(`input`,{ref:d,type:`file`,accept:`.png,.jpg,.jpeg,.gif,.webp,.svg,image/*`,className:`hidden`,onChange:e=>void _(e)})]})]}),(0,P.jsxs)(b,{def:Fi,children:[(0,P.jsx)(a,{label:e(`options.monetBackgroundLayout`),below:(0,P.jsx)(v,{className:`-mx-4`,columns:4,label:e(`options.monetBackgroundLayout`),value:m.backgroundLayout,options:[{value:`half-pane-gradient`,label:e(`options.monetLayoutHalfPane`)},{value:`full-overlay`,label:e(`options.monetLayoutFullOverlay`)}],picture:Bi,onChange:e=>n?.({backgroundLayout:e})})}),(0,P.jsx)(c,{when:m.backgroundLayout===`half-pane-gradient`,children:(0,P.jsx)(E,{...g,sub:!0,label:e(`options.monetHalfPaneOffsetX`),value:m.backgroundHalfPaneOffsetX,min:-40,max:40,step:2,format:e=>`${Math.round(e)}%`,onChange:e=>n?.({backgroundHalfPaneOffsetX:e})})}),(0,P.jsx)(S,{label:e(`options.monetBackgroundDriftEnabled`),note:e(`options.monetBackgroundDriftEnabledDesc`),checked:m.backgroundDriftEnabled,onChange:e=>n?.({backgroundDriftEnabled:e})}),(0,P.jsx)(c,{when:m.backgroundDriftEnabled,children:(0,P.jsx)(E,{...g,sub:!0,label:e(`options.monetBackgroundDriftStrength`),value:m.backgroundDriftStrength,min:0,max:1,step:.05,format:w,onChange:e=>n?.({backgroundDriftStrength:e})})})]}),(0,P.jsxs)(b,{def:Ii,children:[(0,P.jsx)(E,{...g,label:e(`options.monetBackgroundBlur`),value:m.backgroundBlurPx,min:0,max:60,step:2,format:e=>`${Math.round(e)}px`,onChange:e=>n?.({backgroundBlurPx:e})}),(0,P.jsx)(E,{...g,label:e(`options.monetBackgroundSaturation`),value:m.backgroundSaturation,min:0,max:2,step:.05,format:w,onChange:e=>n?.({backgroundSaturation:e})}),(0,P.jsx)(E,{...g,label:e(`options.monetBackgroundGrayscale`),value:m.backgroundGrayscale,min:0,max:1,step:.02,format:w,onChange:e=>n?.({backgroundGrayscale:e})})]}),(0,P.jsxs)(b,{def:Li,children:[(0,P.jsx)(E,{...g,label:e(`options.monetBackgroundOverlayOpacity`),value:m.backgroundOverlayOpacity,min:0,max:1,step:.02,format:w,onChange:e=>n?.({backgroundOverlayOpacity:e})}),(0,P.jsx)(E,{...g,label:e(`options.monetBackgroundWash`),value:m.backgroundWash,min:0,max:1,step:.02,format:w,onChange:e=>n?.({backgroundWash:e})}),(0,P.jsx)(S,{label:e(`options.monetBackgroundStreaksEnabled`),note:e(`options.monetBackgroundStreaksEnabledDesc`),checked:m.backgroundStreaksEnabled,onChange:e=>n?.({backgroundStreaksEnabled:e})}),(0,P.jsx)(a,{label:e(`options.monetBackgroundWashColorMode`),children:(0,P.jsx)(D,{value:m.backgroundWashColorMode,options:[{value:`theme`,label:e(`options.monetBackgroundWashTheme`)},{value:`custom`,label:e(`options.monetBackgroundWashCustom`)}],onChange:e=>n?.({backgroundWashColorMode:e})})}),(0,P.jsx)(c,{when:m.backgroundWashColorMode===`custom`,children:(0,P.jsxs)(a,{sub:!0,label:e(`options.monetBackgroundWashCustomColor`),below:(0,P.jsx)(Ni,{color:m.backgroundWashCustomColor,onChange:e=>n?.({backgroundWashCustomColor:e}),style:{width:`100%`,height:180}}),children:[(0,P.jsx)(`span`,{className:`h-4 w-4 rounded-full shadow-[0_0_0_1px_var(--st-line)]`,style:{backgroundColor:m.backgroundWashCustomColor}}),(0,P.jsx)(h,{children:m.backgroundWashCustomColor.toUpperCase()})]})})]})]})},Hi=new Map,Ui=(e,t,n)=>Math.min(n,Math.max(t,e)),Wi=({coverUrl:e,monetBackgroundImage:t,tuning:n})=>n.backgroundSource===`uploaded-global`?t?.url??e??null:e??t?.url??null,Gi=async e=>{let t=new Image;!e.startsWith(`blob:`)&&!e.startsWith(`data:`)&&(t.crossOrigin=`anonymous`),t.decoding=`async`;let n=new Promise((n,r)=>{t.onload=()=>n(),t.onerror=()=>r(Error(`Failed to load image: ${e}`))});t.src=e;try{await t.decode()}catch{await n}return t},Ki=({coverUrl:e,monetBackgroundImage:t,theme:n,tuning:r})=>JSON.stringify({sourceUrl:Wi({coverUrl:e,monetBackgroundImage:t,tuning:r}),uploadedId:r.backgroundSource===`uploaded-global`?t?.id??null:null,theme:{backgroundColor:n.backgroundColor,primaryColor:n.primaryColor,accentColor:n.accentColor},tuning:{backgroundSource:r.backgroundSource,backgroundBlurPx:r.backgroundBlurPx,backgroundOverlayOpacity:r.backgroundOverlayOpacity,backgroundGrayscale:r.backgroundGrayscale,backgroundSaturation:r.backgroundSaturation,backgroundWash:r.backgroundWash,backgroundWashColorMode:r.backgroundWashColorMode,backgroundWashCustomColor:r.backgroundWashCustomColor,backgroundStreaksEnabled:r.backgroundStreaksEnabled}}),qi=null,Ji=()=>{if(qi!==null)return qi;if(typeof document>`u`)return!1;try{let e=document.createElement(`canvas`);e.width=2,e.height=2;let t=e.getContext(`2d`);return!t||typeof t.filter!=`string`?(qi=!1,!1):(t.fillStyle=`#000000`,t.fillRect(0,0,2,2),t.filter=`blur(1px)`,t.fillStyle=`#ffffff`,t.fillRect(0,0,1,1),qi=t.getImageData(1,1,1,1).data[0]>0,qi)}catch{return qi=!1,!1}},Yi=null,Xi=0,Zi=null,Qi=[],$i=()=>{for(;!Zi&&Qi.length>0;){let e=Qi.shift();if(!e.wanted()){e.request.image.close(),e.settle(void 0);continue}let t=Xi+=1;Zi={...e,id:t};try{ta().postMessage({...e.request,id:t},{transfer:[e.request.image]})}catch{Zi=null,e.request.image.close(),e.settle(null)}}},ea=e=>{let t=Zi;Zi=null,t?.settle(e),$i()},ta=()=>{if(Yi)return Yi;let e=new Worker(new URL(new URL(`monetBackground.worker-BdbhyxNv.js`,import.meta.url).href,``+import.meta.url),{type:`module`});return e.onmessage=e=>{e.data.id===Zi?.id&&(`error`in e.data&&console.warn(`[MonetBackground] The worker could not paint the picture:`,e.data.error),ea(`picture`in e.data?e.data.picture:null))},e.onerror=()=>{e.terminate(),Yi=null,ea(null)},Yi=e,e},na=(e,t)=>new Promise(n=>{Qi.push({request:e,wanted:t,settle:n}),$i()}),ra=async({coverUrl:e,monetBackgroundImage:t,theme:n,tuning:r},i)=>{let a=Wi({coverUrl:e,monetBackgroundImage:t,tuning:r});if(!a)return null;let o=await na({image:await createImageBitmap(await Gi(a)),colors:{backgroundColor:n.backgroundColor,primaryColor:n.primaryColor,accentColor:n.accentColor},tuning:r,blurPx:Ji()?Ui(r.backgroundBlurPx,0,60):null},i);if(!o)return o;let s=URL.createObjectURL(o),c=new Image;c.src=s;try{await c.decode()}catch(e){throw URL.revokeObjectURL(s),e}return s},ia=e=>{let t=Ki(e),n=Hi.get(t);if(!n){let r={url:Promise.resolve(null),holders:0},i=()=>r.holders>0||(Hi.get(t)===r&&Hi.delete(t),!1),a=()=>{Hi.get(t)===r&&Hi.delete(t)};r.url=ra(e,i).then(e=>(e===null&&a(),e??null),e=>(console.warn(`[MonetBackground] The picture could not be made:`,e),a(),null)),Hi.set(t,r),n=r}let r=n;r.holders+=1;let i=!1;return{url:r.url,release:()=>{i||(i=!0,--r.holders)}}},aa=240,oa=76,sa=156,ca=3.4,la=.035,ua=.01,da=12.9898,fa=78.233,pa=39.425,ma=(e,t)=>(e%t+t)%t,ha=(e,t)=>{let n=Math.sin(e*127.1+t*311.7)*43758.5453;return n-Math.floor(n)},ga=e=>e*e*(3-2*e),_a=(e,t,n)=>{let r=Math.floor(e),i=ha(ma(r,t),n);return i+(ha(ma(r+1,t),n)-i)*ga(e-r)},va=(e,t)=>{let n=_a(e,oa,t),r=_a(e*2,152,t+17.31);return(n*.68+r*.32)*2-1},ya=e=>{let t=e.reduce((e,t)=>Math.max(e,Math.abs(t)),0);return t>0?e.map(e=>e/t):e},ba=e=>{let t=Math.min(1,Math.max(0,e)),n=ca*t,r=1+n/100*2+ua,i=la*t,a=[],o=[],s=[];for(let e=0;e<=sa;e+=1){let t=oa*e/sa;a.push(va(t,da)),o.push(va(t,fa)),s.push(va(t,pa))}let c=ya(a),l=ya(o),u=ya(s);return{keyframes:c.map((e,t)=>({transform:`translate3d(${(e*n).toFixed(4)}%, ${(l[t]*n).toFixed(4)}%, 0) scale(${(r+i*((u[t]+1)/2)).toFixed(5)})`})),durationMs:aa*1e3,maxTravelPercent:n,minScale:r}},xa=180,Sa=(e,t,n)=>Math.min(n,Math.max(t,e)),Ca=(e,t,n,r)=>{(0,N.useEffect)(()=>{let i=e.current;if(!i||!t||n<=0||typeof i.animate!=`function`||r)return;let a=ba(n),o=i.animate(a.keyframes,{duration:a.durationMs,iterations:1/0,easing:`linear`});return()=>o.cancel()},[t,e,n,r])},wa=(e,t,n)=>n.backgroundSource===`uploaded-global`?t?.url??e??null:e??t?.url??null,Ta=({coverUrl:e,monetBackgroundImage:t,theme:n,isDaylight:r=!1,tuning:i=j,transparentBackground:a=!1,staticMode:o=!1})=>{let[c,l]=(0,N.useState)(null),[u,d]=(0,N.useState)(!1),m=wa(e,t,i),h=Ot(),[g,_]=(0,N.useState)(null),v=(0,N.useRef)(null),y=(0,N.useMemo)(()=>`linear-gradient(135deg, ${M(n.accentColor,.22)}, ${M(n.backgroundColor,.96)} 50%, ${M(n.primaryColor,.18)})`,[n]),b=(0,N.useMemo)(()=>`linear-gradient(90deg, ${M(n.backgroundColor,.18)} 0%, ${M(n.backgroundColor,.32)} 34%, ${M(n.backgroundColor,.66)} 70%, ${M(n.backgroundColor,.82)} 100%)`,[n]),x=(0,N.useMemo)(()=>Ki({coverUrl:e,monetBackgroundImage:t,theme:n,tuning:i}),[e,t,n,i]);(0,N.useEffect)(()=>{let r=!1,o;if(!m||a)return l(null),d(!1),h(),()=>{r=!0};d(!0);let s={coverUrl:e,monetBackgroundImage:t,theme:n,tuning:i},c=m===v.current?null:ia(s),u=null;return o=window.setTimeout(()=>{u=ia(s),u.url.then(e=>{r||(l(t=>t===e?t:e),d(!1),v.current=m,e&&_(t=>t??e),h())})},xa),()=>{r=!0,o!==void 0&&window.clearTimeout(o),c?.release(),u?.release()}},[x,m,a,h]);let S=(0,N.useRef)(null),C=Sa(i.backgroundDriftStrength??0,0,1),w=!!i.backgroundDriftEnabled&&!o&&C>0;Ca(S,w,C,f(`monetBackground`));let T=(0,N.useMemo)(()=>w?{willChange:`transform`}:void 0,[w]),E=(0,N.useMemo)(()=>Ji(),[])?0:i.backgroundBlurPx,D=(0,N.useMemo)(()=>E<=0?{}:{filter:`blur(${E}px)`,WebkitFilter:`blur(${E}px)`,transform:`scale(1.1) translateZ(0)`},[E]);if(a)return null;let O=c?`url(${c})`:m?`linear-gradient(135deg, ${M(n.accentColor,.2)}, ${M(n.backgroundColor,.78)}), url(${m})`:y,k=u?{[Et]:``}:{},A=c||m||`fallback`,ee=A!==g&&{opacity:0};if(i.backgroundLayout===`full-overlay`)return(0,P.jsxs)(`div`,{className:`absolute inset-0 z-0 overflow-hidden`,...k,children:[(0,P.jsx)(`div`,{ref:S,className:`absolute inset-0`,style:T,children:(0,P.jsx)(p,{initial:!1,children:(0,P.jsx)(s.div,{initial:ee,animate:{opacity:1},exit:{opacity:0},transition:{duration:.8,ease:`easeInOut`},className:`absolute inset-0`,style:{backgroundColor:n.backgroundColor,backgroundImage:O,backgroundSize:`cover`,backgroundPosition:`center`,...D}},A)})}),(0,P.jsx)(`div`,{className:`absolute inset-0`,style:{background:b}})]});let te=(r?.7:.3)+Sa(i.backgroundOverlayOpacity,0,1)*.16,ne=Sa(50+i.backgroundHalfPaneOffsetX,10,90);return(0,P.jsxs)(`div`,{className:`absolute inset-0 z-0 overflow-hidden`,...k,children:[(0,P.jsx)(`div`,{className:`absolute inset-0`,style:{backgroundColor:n.backgroundColor,backgroundImage:y}}),(0,P.jsx)(p,{initial:!1,children:c||m?(0,P.jsx)(`div`,{className:`absolute inset-y-0 left-0 w-[72%] sm:w-[68%] lg:w-[60%] overflow-hidden`,style:{WebkitMaskImage:`linear-gradient(90deg, rgba(0,0,0,1) 0%, rgba(0,0,0,0.94) 48%, rgba(0,0,0,0.46) 74%, rgba(0,0,0,0) 100%)`,maskImage:`linear-gradient(90deg, rgba(0,0,0,1) 0%, rgba(0,0,0,0.94) 48%, rgba(0,0,0,0.46) 74%, rgba(0,0,0,0) 100%)`},children:(0,P.jsx)(`div`,{ref:S,className:`absolute inset-0`,style:T,children:(0,P.jsx)(s.div,{initial:ee,animate:{opacity:te},exit:{opacity:0},transition:{duration:.8,ease:`easeInOut`},className:`absolute inset-0`,style:{backgroundImage:O,backgroundRepeat:`no-repeat`,backgroundSize:`cover`,backgroundPosition:`${ne}% center`,...D}},A)})}):null}),(0,P.jsx)(`div`,{className:`absolute inset-0`,style:{background:`linear-gradient(90deg, ${M(n.backgroundColor,.14)} 0%, ${M(n.backgroundColor,.28)} 28%, ${M(n.backgroundColor,.62)} 64%, ${M(n.backgroundColor,.86)} 100%)`}}),(0,P.jsx)(`div`,{className:`absolute inset-0`,style:{backgroundImage:`radial-gradient(circle at 18% 34%, ${M(n.accentColor,.18)}, transparent 36%)`,backgroundSize:`cover`,backgroundPosition:`center`}}),(0,P.jsx)(`div`,{className:`absolute inset-0`,style:{background:b}})]})},Ea=new Set([`blob:`,`data:`,`file:`,`filesystem:`]),Da=/(?:^|\.)mzstatic\.com$/i,Oa=/\/(\d+)x(\d+)([a-z]{2})?\.(jpe?g|png|webp)$/i,ka=5e3,Aa=/\.(?:googleusercontent|ggpht)\.com$/i,ja=/=w(\d+)-h(\d+)((?:-[^=/]*)?)$/,Ma=[512,1024],Na=e=>{let t=Math.max(1,Math.round(e));return Ma.find(e=>e>=t)??Ma[Ma.length-1]},Pa=(e,t)=>(e.searchParams.set(`size`,String(Na(t))),e.toString()),Fa=e=>e&&e[1]===e[2]?Number(e[1]):null,Ia=e=>Da.test(e.hostname)&&Fa(Oa.exec(e.pathname))!==null,La=(e,t)=>(e.pathname=e.pathname.replace(Oa,(e,n,r,i=``,a)=>`/${t}x${t}${i}.${a}`),e.toString()),Ra=e=>Aa.test(e.hostname)&&Fa(ja.exec(e.pathname))!==null,za=(e,t)=>(e.pathname=e.pathname.replace(ja,(e,n,r,i)=>`=w${t}-h${t}${i}`),e.toString()),Ba=e=>{let t=Number(String(e??``).split(/[xy]/i)[0]);return Number.isFinite(t)&&t>0?t:null},Va=[{provider:`apple`,sized:(e,t)=>Ia(e)?La(e,t):null,identity:e=>Ia(e)?`apple:${e.pathname.replace(Oa,`/*`)}`:null,original:e=>Ia(e)?La(e,ka):null,requestedSize:e=>Ia(e)?Ba(Oa.exec(e.pathname)?.[1]):void 0},{provider:`google`,sized:(e,t)=>Ra(e)?za(e,t):null,identity:e=>Ra(e)?`google:${e.pathname.replace(ja,``)}`:null,original:e=>Ra(e)?(e.pathname=e.pathname.replace(ja,`=s0`),e.toString()):null,requestedSize:e=>Ra(e)?Ba(ja.exec(e.pathname)?.[1]):void 0}],Ha=(e,t)=>{for(let n of Va){let r=t(n,e);if(r!=null)return r}},Ua=e=>{let t=e?.trim()??``;if(!t)return``;try{return Ha(new URL(t),(e,t)=>e.original(t))??t}catch{return t}},Wa=(e,t)=>{let n=e?.trim()??``;if(!n)return``;let r=Math.max(1,Math.round(t));try{let e=new URL(n);return Ea.has(e.protocol)?n:e.protocol===`folia-cover:`?Pa(e,r):Ha(e,(e,t)=>e.sized(t,r))||(e.pathname.includes(`getCoverArt`)?(e.searchParams.set(`size`,String(r)),e.toString()):n)}catch{if(n.startsWith(`/__folia_cover/`)){let e=new URL(n,`https://folia.local`);return e.searchParams.set(`size`,String(Na(r))),`${e.pathname}${e.search}`}for(let e of Va){let t=e.sizedText?.(n,r);if(t)return t}return n}},Ga=e({default:()=>Ja}),Ka={"cover-derived":`options.monetBackgroundSourceCover`,"uploaded-global":`options.monetBackgroundSourceUploaded`},qa=e=>e&&Ua(e),Ja=St({mode:`monet`,order:20,labelKey:`options.visualizerBackgroundModeMonet`,labelFallback:`Monet`,glyph:(0,P.jsxs)(P.Fragment,{children:[(0,P.jsx)(`rect`,{x:`3.5`,y:`4.5`,width:`17`,height:`15`,rx:`2`}),(0,P.jsx)(`path`,{d:`M20.5 8.5L8 19.5`,opacity:`0.55`})]}),song:({config:e,coverUrl:t})=>[wa(qa(t),e?.customImage,e?.monet?.tuning??j)],render:({config:e,coverUrl:t,theme:n,isDaylight:r,staticMode:i})=>(0,P.jsx)(Ta,{coverUrl:qa(t),monetBackgroundImage:e?.customImage,theme:n,isDaylight:r,tuning:e?.monet?.tuning,transparentBackground:e?.transparent,staticMode:i}),renderSettingsPanel:({config:e,actions:t,t:n,onSliderPointerDown:r,onSliderCommit:i})=>(0,P.jsx)(Vi,{t:n,tuning:e?.monet?.tuning??j,onTuningChange:t?.monet?.onTuningChange,monetBackgroundImage:e?.customImage,onUploadMonetBackgroundImage:t?.customImage?.onUpload,onClearMonetBackgroundImage:t?.customImage?.onClear,isLoadingMonetBackgroundImage:t?.customImage?.isLoading,onSliderPointerDown:r,onSliderCommit:i}),renderQuickControls:({config:e,actions:t,t:n})=>{let r=e?.monet?.tuning??j,i=r.backgroundLayout===`full-overlay`,a=n(i?`options.monetLayoutFullOverlay`:`options.monetLayoutHalfPane`),o=e=>t?.monet?.onTuningChange?.(e),s=r.backgroundSource,c=n(Ka[s]),l=!!e?.customImage;return(0,P.jsxs)(P.Fragment,{children:[(0,P.jsx)(Ee,{label:a,title:`${n(`options.monetBackgroundLayout`)}: ${a}`,onClick:()=>o({backgroundLayout:i?`half-pane-gradient`:`full-overlay`})}),(0,P.jsx)(Ee,{label:c,title:`${n(`options.monetBackgroundSource`)}: ${c}`,disabled:!l&&s===`cover-derived`,onClick:()=>o({backgroundSource:l&&s===`cover-derived`?`uploaded-global`:`cover-derived`})}),(0,P.jsx)(Se,{active:r.backgroundStreaksEnabled,label:n(`options.monetBackgroundStreaksEnabled`),onToggle:()=>o({backgroundStreaksEnabled:!r.backgroundStreaksEnabled}),children:(0,P.jsx)(pt,{size:14})}),(0,P.jsx)(Se,{active:r.backgroundDriftEnabled,label:n(`options.monetBackgroundDriftEnabled`),onToggle:()=>o({backgroundDriftEnabled:!r.backgroundDriftEnabled}),children:(0,P.jsx)(ve,{size:14})})]})},resetSettings:e=>e?.monet?.onResetTuning?.()}),Ya=1.8,Xa=.01,Za=16/9,Qa={fiberSize:.2,crumples:.35,crumpleSize:.35,folds:.65,foldCount:5,drops:.2,seed:5.8},$a={perspective:.4,count:20,focusCenter:.55,focusEdges:.8,swirl:.08,lensCircle:.1},eo=e=>Math.min(1,Math.max(0,e)),to=e=>Math.min(Ya,Math.max(1,e)),no=e=>e<=1?1:to(e+Xa),ro=e=>no(1/(1-2*Math.min(Math.max(e,0),.45))),io=(e,t,n)=>n&&!t?!e:e,ao=(e,t,n)=>io(!e,t,n),oo=(e,t)=>{let{folds:n,crumples:r,drops:i}=Qa;return ro(.02*(2*n+1.5*r+.2*i+.75*eo(e)+.1*eo(t)))},so=(e,t)=>{let n=.5*Math.hypot(Za,1),r=eo(t),i=.7*r**(1.3+2.7*r)*(1-$a.focusEdges),a=Math.max(.35,1-i/n);if(e<=0)return no(1/a);let o=Math.min(e,1)*1.4,s=e=>{let t=2*n/e;return Math.tan(t*o)/Math.tan(o)/t},c=Math.max(1,2*n*o/1.45);if(c>=Ya||s(Ya)>Ya*a)return Ya;if(c===1&&s(1)<=a)return no(1/a);let l=Ya;for(let e=0;e<32;e+=1){let e=(c+l)/2;s(e)>e*a?c=e:l=e}return no(l)},co=` .:-+=o*#@`,lo={" ":[`.....`,`.....`,`.....`,`.....`,`.....`,`.....`,`.....`],".":[`.....`,`.....`,`.....`,`.....`,`.....`,`..#..`,`.....`],":":[`.....`,`.....`,`..#..`,`.....`,`.....`,`..#..`,`.....`],"-":[`.....`,`.....`,`.....`,`.###.`,`.....`,`.....`,`.....`],"+":[`.....`,`.....`,`..#..`,`.###.`,`..#..`,`.....`,`.....`],"=":[`.....`,`.....`,`.###.`,`.....`,`.###.`,`.....`,`.....`],o:[`.....`,`.....`,`..##.`,`.#..#`,`.#..#`,`..##.`,`.....`],"*":[`.....`,`..#..`,`#.#.#`,`.###.`,`#.#.#`,`..#..`,`.....`],"#":[`.....`,`.#.#.`,`#####`,`.#.#.`,`#####`,`.#.#.`,`.....`],"@":[`..##.`,`.#..#`,`.#.##`,`.#.##`,`.#...`,`..###`,`.....`]},uo=[[`.....`,`...#.`,`...#.`,`..#..`,`.#...`,`.#...`,`.....`],[`.....`,`..#..`,`..#..`,`..#..`,`..#..`,`..#..`,`.....`],[`.....`,`.#...`,`.#...`,`..#..`,`...#.`,`...#.`,`.....`]],fo=co.indexOf(`-`),po=10+uo.length,mo=e=>e.join(``).split(`#`).length-1,ho=()=>[...Array.from(co,e=>lo[e].slice().reverse()),...uo.map(e=>e.slice().reverse())],go=null,_o=()=>{if(go)return go;let e=ho(),t=5*e.length,n=new Uint8Array(t*7);return e.forEach((e,r)=>{for(let i=0;i<7;i++)for(let a=0;a<5;a++)e[i][a]===`#`&&(n[i*t+r*5+a]=255)}),go={data:n,width:t,height:7,covers:Float32Array.from(e,e=>mo(e)/35)},go},vo=35,yo=`#version 300 es
void main() {
    vec2 p = vec2(float((gl_VertexID << 1) & 2), float(gl_VertexID & 2));
    gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);
}`,bo=`#version 300 es
precision highp float;
uniform sampler2D tImg, tMap;
uniform vec2 uRes, uCoverScale, uWind;
uniform float uT, uMotion, uLight, uImgLod;
out vec4 outColor;
const float TAU = 6.28318530718;
const float PI = 3.14159265359;

float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
// Value noise repeating every per lattice cells, so shifting it by whole periods over one loop
// brings it back to the start. Only the drift axis needs to wrap.
float pnoise(vec2 p, vec2 per) {
    vec2 i = floor(p), f = fract(p), u = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(mod(i, per)), hash(mod(i + vec2(1, 0), per)), u.x),
               mix(hash(mod(i + vec2(0, 1), per)), hash(mod(i + vec2(1, 1), per)), u.x), u.y);
}
float pfbm(vec2 p, vec2 per) {
    float s = 0.0, a = 0.5;
    for (int i = 0; i < 4; i++) { s += a * pnoise(p, per); p *= 2.0; per *= 2.0; a *= 0.5; }
    return s / 0.9375;
}
vec3 toLin(vec3 c) { return pow(max(c, 0.0), vec3(2.2)); }
vec2 imgUv(vec2 uv) { return (uv - 0.5) * uCoverScale + 0.5; }
vec2 isoOf(vec2 uv) { return vec2(uv.x * uRes.x / uRes.y, uv.y); }
vec2 windFrame(vec2 q) { return vec2(dot(q, uWind), dot(q, vec2(-uWind.y, uWind.x))); }

// The sun swings around the light already in the picture.
vec3 sunDir() {
    float az = uLight + 0.7 * sin(TAU * uT) + 0.15 * sin(TAU * 2.0 * uT + 1.3);
    float el = 0.8 + 0.25 * sin(TAU * uT + 2.1);
    return normalize(vec3(cos(az), sin(az), el));
}
// Light breaking through drifting cloud gaps.
float sunPool(vec2 rq) { return smoothstep(0.32, 0.72, pfbm(rq * 1.3 + vec2(0.0, 5.1) - vec2(2.0 * uT, 0.0), vec2(2.0, 1000.0))); }
// Relights the hills: normals from the ridge and clump heights, against how the picture was lit.
float relight(vec2 uv) {
    vec2 px = 1.5 / vec2(textureSize(tMap, 0));
    vec4 l = texture(tMap, uv - vec2(px.x, 0.0)), r = texture(tMap, uv + vec2(px.x, 0.0));
    vec4 d = texture(tMap, uv - vec2(0.0, px.y)), u = texture(tMap, uv + vec2(0.0, px.y));
    vec3 N = normalize(vec3((l.r - r.r) * 7.0 + (l.g - r.g) * 2.5, (d.r - u.r) * 7.0 + (d.g - u.g) * 2.5, 1.0));
    vec3 L0 = normalize(vec3(cos(uLight), sin(uLight), 0.75));
    return clamp((0.3 + max(dot(N, sunDir()), 0.0)) / (0.3 + max(dot(N, L0), 0.0)), 0.5, 2.0);
}

void main() {
    vec2 cell = floor(gl_FragCoord.xy);
    vec2 cellPx = vec2(5.0, 7.0);
    vec2 centre = (cell + 0.5) * cellPx / uRes;
    vec4 m = texture(tMap, imgUv(centre));

    // Texture direction, signed downwind; where the picture has no clear direction, the wind's
    // with a little scatter.
    vec2 sv = m.ba * 2.0 - 1.0;
    float coh = length(sv);
    float windAng = atan(uWind.y, uWind.x);
    float th = 0.5 * atan(sv.y, sv.x);
    vec2 d = vec2(cos(th), sin(th));
    if (dot(d, uWind) < 0.0) d = -d;
    float combed = coh > 1e-4 ? atan(d.y, d.x) : windAng;
    float seed = hash(cell + 17.0);
    float base = mix(windAng + (seed - 0.5) * 0.9, combed, smoothstep(0.04, 0.3, coh));

    // The school: a broad turning wave sweeps downwind, sub-schools drift through it and turn at
    // their own moments, the whole field leans, and each cell adds a small motion of its own.
    vec2 rq = windFrame(isoOf(centre));
    float sub = pfbm(rq * 2.2 - vec2(8.0 * uT, 0.0), vec2(4.0, 1000.0)) * 2.0 - 1.0;
    float lean = 0.3 * sin(TAU * uT);
    float gust = smoothstep(0.25, 0.9, (0.5 + 0.5 * sin(TAU * 1.6 * rq.x - TAU * 3.0 * uT))
                 * (0.5 + 0.9 * pfbm(rq * 4.0 - vec2(8.0 * uT, 0.0), vec2(8.0, 1000.0))));
    float own = 0.12 * sin(TAU * 6.0 * uT + seed * TAU) + 0.06 * sin(TAU * 9.0 * uT + seed * TAU * 1.7);
    float wave = sin(TAU * (1.25 * rq.x + 0.3 * rq.y) - TAU * 3.0 * (uT - 0.03) + 2.0 * sub);
    float heading = 0.62 * wave + 0.38 * sub + lean;
    float bend = clamp(heading * (1.05 + 0.6 * gust) + own, -1.45, 1.45) * uMotion;
    float ang = base + 0.55 * bend;

    // The cell takes its colour from where the bent strand's tip has swung to.
    vec2 sway = (vec2(cos(ang), sin(ang)) - vec2(cos(base), sin(base))) * 9.0;
    vec3 sum = vec3(0.0), mx = vec3(0.0);
    for (int y = 0; y < 7; y++) for (int x = 0; x < 5; x++) {
        vec2 uv = (cell * cellPx + vec2(x, y) + 0.5 - sway) / uRes;
        vec3 c = toLin(textureLod(tImg, imgUv(uv), uImgLod).rgb);
        sum += c;
        mx = max(mx, c);
    }
    // Leans toward the brightest pixel to keep glints; the glyph pass brings the exposure back.
    vec3 c = mix(sum / ${vo}.0, mx, 0.3);

    float live = min(uMotion, 1.0);
    float conf = smoothstep(0.08, 0.45, coh);
    float pool = mix(0.88, 1.12, sunPool(rq));
    c *= mix(1.0, mix(1.0, relight(imgUv(centre)), 0.5) * pool, live);
    // A cell lights up when its strand turns across the sun, so turning regions flash together.
    vec3 T = normalize(vec3(cos(ang), sin(ang), 0.55));
    vec3 H = normalize(sunDir() + vec3(0.0, 0.0, 1.0));
    float tdh = dot(T, H);
    float glint = pow(sqrt(max(0.0, 1.0 - tdh * tdh)), 70.0);
    c += vec3(1.0, 0.96, 0.86) * glint * (0.25 + 0.6 * gust) * (0.3 + dot(c, vec3(2.0))) * 0.5 * live * conf;

    float theta = mod(ang, PI);
    float bin = mod(floor(theta / (PI / 8.0) + 0.5), 8.0);
    // The bin and the confidence share alpha: bin + 0.05 + 0.9 * conf over the bin count. The 0.05
    // keeps an 8-bit round-down from dropping into the bin below.
    outColor = vec4(clamp(pow(max(c, 0.0), vec3(1.0 / 2.2)), 0.0, 1.0), (bin + 0.05 + 0.9 * conf) / 8.0);
}`,xo=`#version 300 es
precision highp float;
precision highp int;
uniform sampler2D tCells, tAtlas;
uniform vec2 uRes;
uniform float uCover[${po}];
uniform bool uThemeColors, uInvert;
uniform vec3 uBack, uFront, uHighlight;
out vec4 outColor;
float luma(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }

void main() {
    ivec2 fc = ivec2(gl_FragCoord.xy);
    ivec2 cellPx = ivec2(5, 7);
    ivec2 cell = fc / cellPx;
    ivec2 local = fc - cell * cellPx;
    vec4 texel = texelFetch(tCells, cell, 0);
    vec3 c = texel.rgb;
    float l = luma(c);
    float a = texel.a * 8.0;
    float bin = floor(a);
    float conf = clamp((fract(a) - 0.05) / 0.9, 0.0, 1.0);
    // Which luminance picks the glyph: in the theme palette it can be turned over, as the
    // dithering effect does for a light theme.
    float lv = uThemeColors && uInvert ? 1.0 - l : l;
    float v = smoothstep(0.0, 0.8, lv);
    int idx;
    if (conf > 0.55 && v > 0.1 && v < 0.6) {
        // Eight bins onto - / | \\ (0, 45, 90, 135 degrees).
        int line = ((int(bin) + 1) / 2) % 4;
        idx = line == 0 ? ${fo} : 10 + line - 1;
    } else {
        idx = clamp(int(floor(pow(v, 1.3) * 10.0)), 0, 9);
    }
    float lit = texelFetch(tAtlas, ivec2(idx * 5 + local.x, local.y), 0).r;

    if (uThemeColors) {
        // Characters in the theme's front colour, the brightest toward its highlight, fading into the
        // backdrop where the picture is dark; the gaps are the backdrop itself.
        vec3 ink = mix(uFront, uHighlight, smoothstep(0.55, 0.95, lv));
        ink = mix(uBack, ink, 0.45 + 0.55 * smoothstep(0.0, 0.7, lv));
        outColor = vec4(lit > 0.5 ? ink : uBack, 1.0);
        return;
    }

    float f = uCover[idx];
    // What the cell should average to. The cell colour leans toward its brightest pixel, so this
    // scale brings it back to the picture's exposure; shadows end a little deeper.
    float target = l * (0.82 + 0.17 * smoothstep(0.15, 0.7, l));
    // Characters: the cell's own colour, brightened a lot in shadow so they read, only a little in
    // highlights so they stay natural.
    float mxc = max(c.r, max(c.g, c.b));
    vec3 hue = c / max(mxc, 1e-4);
    float boost = mix(2.0, 1.3, smoothstep(0.2, 0.7, l));
    float gv = min(min(1.0, mxc * boost), target / max(f * max(luma(hue), 1e-4), 1e-4));
    vec3 ink = hue * gv;
    // Soft shoulder: near full brightness a character eases toward warm cream instead of going neon.
    float shoulder = smoothstep(0.75, 1.0, gv);
    ink = mix(ink, vec3(luma(ink)) * vec3(1.04, 1.0, 0.82), 0.35 * shoulder);
    float lg = luma(ink);
    // The glow behind the characters makes up the rest of the cell's brightness.
    float b = f < 0.999 ? clamp((target - f * lg) / ((1.0 - f) * max(l, 1e-4)), 0.0, 1.0 / max(mxc, 1e-4)) : 0.0;
    vec3 col = lit > 0.5 ? ink : c * b;
    vec2 vg = (gl_FragCoord.xy / uRes - 0.5) * vec2(1.15, 0.85);
    col *= 1.0 - 0.22 * pow(clamp(dot(vg, vg) * 2.4, 0.0, 1.0), 1.6);
    outColor = vec4(col, 1.0);
}`,So=130*Math.PI/180,Co=(e,t,n)=>{let r=e.createShader(t);if(!r)throw Error(`createShader failed`);if(e.shaderSource(r,n),e.compileShader(r),!e.getShaderParameter(r,e.COMPILE_STATUS)&&!e.isContextLost()){let t=e.getShaderInfoLog(r);throw e.deleteShader(r),Error(`ascii shader: ${t??`compile failed`}`)}return r},wo=(e,t)=>{let n=e.createProgram(),r=Co(e,e.VERTEX_SHADER,yo),i=Co(e,e.FRAGMENT_SHADER,t);if(e.attachShader(n,r),e.attachShader(n,i),e.linkProgram(n),e.deleteShader(r),e.deleteShader(i),!e.getProgramParameter(n,e.LINK_STATUS)&&!e.isContextLost()){let t=e.getProgramInfoLog(n);throw e.deleteProgram(n),Error(`ascii program: ${t??`link failed`}`)}return n},To=(e,t)=>{let n=e.createTexture();return e.bindTexture(e.TEXTURE_2D,n),e.texParameteri(e.TEXTURE_2D,e.TEXTURE_MIN_FILTER,t),e.texParameteri(e.TEXTURE_2D,e.TEXTURE_MAG_FILTER,t===e.LINEAR_MIPMAP_LINEAR?e.LINEAR:t),e.texParameteri(e.TEXTURE_2D,e.TEXTURE_WRAP_S,e.CLAMP_TO_EDGE),e.texParameteri(e.TEXTURE_2D,e.TEXTURE_WRAP_T,e.CLAMP_TO_EDGE),n},Eo=e=>{let t=e.getContext(`webgl2`,{antialias:!1,depth:!1,stencil:!1,alpha:!1,premultipliedAlpha:!1,preserveDrawingBuffer:!1});if(!t)return null;let n=wo(t,bo),r=wo(t,xo),i=t.createVertexArray(),a=(e,n)=>Object.fromEntries(n.map(n=>[n,t.getUniformLocation(e,n)])),o=a(n,[`tImg`,`tMap`,`uRes`,`uCoverScale`,`uWind`,`uT`,`uMotion`,`uLight`,`uImgLod`]),s=a(r,[`tCells`,`tAtlas`,`uRes`,`uCover`,`uThemeColors`,`uInvert`,`uBack`,`uFront`,`uHighlight`]),c=To(t,t.LINEAR_MIPMAP_LINEAR),l=To(t,t.LINEAR),u=To(t,t.NEAREST),d=To(t,t.NEAREST),f=_o();t.pixelStorei(t.UNPACK_ALIGNMENT,1),t.bindTexture(t.TEXTURE_2D,d),t.texImage2D(t.TEXTURE_2D,0,t.R8,f.width,f.height,0,t.RED,t.UNSIGNED_BYTE,f.data);let p=t.createFramebuffer(),m=1,h=1,g=1,_=1,v=null,y=[1,0],b=(n,r)=>{m=Math.max(1,Math.round(n)),h=Math.max(1,Math.round(r)),e.width!==m&&(e.width=m),e.height!==h&&(e.height=h),g=Math.ceil(m/5),_=Math.ceil(h/7),t.bindTexture(t.TEXTURE_2D,u),t.texImage2D(t.TEXTURE_2D,0,t.RGBA8,g,_,0,t.RGBA,t.UNSIGNED_BYTE,null),t.bindFramebuffer(t.FRAMEBUFFER,p),t.framebufferTexture2D(t.FRAMEBUFFER,t.COLOR_ATTACHMENT0,t.TEXTURE_2D,u,0),t.bindFramebuffer(t.FRAMEBUFFER,null)};return b(e.width,e.height),{setImage:(e,n)=>{t.bindTexture(t.TEXTURE_2D,c),t.pixelStorei(t.UNPACK_FLIP_Y_WEBGL,!0),t.texImage2D(t.TEXTURE_2D,0,t.RGBA8,t.RGBA,t.UNSIGNED_BYTE,e),t.pixelStorei(t.UNPACK_FLIP_Y_WEBGL,!1),t.generateMipmap(t.TEXTURE_2D),t.bindTexture(t.TEXTURE_2D,l),t.texImage2D(t.TEXTURE_2D,0,t.RGBA8,n.width,n.height,0,t.RGBA,t.UNSIGNED_BYTE,n.data),v={width:e.width,height:e.height},y=[Math.cos(n.dominant),Math.sin(n.dominant)]},hasImage:()=>v!==null,resize:b,draw:e=>{if(!v||t.isContextLost())return;let a=m/h,b=v.width/Math.max(1,v.height),x=a>b?1:a/b,S=a>b?b/a:1,C=Math.max(0,Math.log2(v.width*x/m));t.bindVertexArray(i),t.disable(t.BLEND),t.bindFramebuffer(t.FRAMEBUFFER,p),t.viewport(0,0,g,_),t.useProgram(n),t.activeTexture(t.TEXTURE0),t.bindTexture(t.TEXTURE_2D,c),t.activeTexture(t.TEXTURE1),t.bindTexture(t.TEXTURE_2D,l),t.uniform1i(o.tImg,0),t.uniform1i(o.tMap,1),t.uniform2f(o.uRes,m,h),t.uniform2f(o.uCoverScale,x,S),t.uniform2f(o.uWind,y[0],y[1]),t.uniform1f(o.uT,e.t),t.uniform1f(o.uMotion,e.motion),t.uniform1f(o.uLight,So),t.uniform1f(o.uImgLod,C),t.drawArrays(t.TRIANGLES,0,3),t.bindFramebuffer(t.FRAMEBUFFER,null),t.viewport(0,0,m,h),t.useProgram(r),t.activeTexture(t.TEXTURE0),t.bindTexture(t.TEXTURE_2D,u),t.activeTexture(t.TEXTURE1),t.bindTexture(t.TEXTURE_2D,d),t.uniform1i(s.tCells,0),t.uniform1i(s.tAtlas,1),t.uniform2f(s.uRes,m,h),t.uniform1fv(s.uCover,f.covers),t.uniform1i(s.uThemeColors,+!!e.themeColors),t.uniform1i(s.uInvert,+!!e.invert),t.uniform3fv(s.uBack,e.palette.back),t.uniform3fv(s.uFront,e.palette.front),t.uniform3fv(s.uHighlight,e.palette.highlight),t.drawArrays(t.TRIANGLES,0,3),t.bindVertexArray(null)},dispose:()=>{t.deleteTexture(c),t.deleteTexture(l),t.deleteTexture(u),t.deleteTexture(d),t.deleteFramebuffer(p),t.deleteProgram(n),t.deleteProgram(r),t.deleteVertexArray(i),t.getExtension(`WEBGL_lose_context`)?.loseContext()}}},Do=320/640,Oo=(e,t,n,r)=>{let i=Math.max(1,Math.ceil(r*3)),a=new Float32Array(2*i+1),o=0;for(let e=-i;e<=i;e++)a[e+i]=Math.exp(-(e*e)/(2*r*r)),o+=a[e+i];for(let e=0;e<a.length;e++)a[e]/=o;let s=new Float32Array(t*n),c=new Float32Array(t*n);for(let r=0;r<n;r++){let n=r*t;for(let r=0;r<t;r++){let o=0;for(let s=-i;s<=i;s++)o+=e[n+Math.min(t-1,Math.max(0,r+s))]*a[s+i];s[n+r]=o}}for(let e=0;e<n;e++)for(let r=0;r<t;r++){let o=0;for(let c=-i;c<=i;c++)o+=s[Math.min(n-1,Math.max(0,e+c))*t+r]*a[c+i];c[e*t+r]=o}return c},ko=e=>{let t=Float32Array.from(e).sort(),n=t[Math.floor(e.length*.01)],r=t[Math.floor(e.length*.99)],i=Math.max(r-n,1e-6);return e.map(e=>Math.min(1,Math.max(0,(e-n)/i)))},Ao=(e,t,n)=>{let r=new Float32Array(t*n);for(let i=0;i<n;i++)for(let a=0;a<t;a++){let o=(i*t+a)*4;r[(n-1-i)*t+a]=(.2126*e[o]+.7152*e[o+1]+.0722*e[o+2])/255}let i=ko(Oo(r,t,n,14*Do)),a=ko(Oo(r,t,n,3.5*Do)),o=Oo(r,t,n,Math.max(.6,1*Do)),s=new Float32Array(t*n),c=new Float32Array(t*n),l=new Float32Array(t*n);for(let e=1;e<n-1;e++)for(let n=1;n<t-1;n++){let r=e*t+n,i=(o[r+1]-o[r-1])*.5,a=(o[r+t]-o[r-t])*.5;s[r]=i*i,c[r]=a*a,l[r]=i*a}let u=4*Do,d=Oo(s,t,n,u),f=Oo(c,t,n,u),p=Oo(l,t,n,u),m=new Uint8Array(t*n*4),h=0,g=0;for(let e=0;e<t*n;e++){let t=d[e]+f[e]+1e-9,n=-(d[e]-f[e])/t,r=-(2*p[e])/t;h+=n,g+=r,m[e*4]=i[e]*255,m[e*4+1]=a[e]*255,m[e*4+2]=(.5+.5*n)*255,m[e*4+3]=(.5+.5*r)*255}let _=.5*Math.atan2(g,h);return Math.abs(Math.cos(_))<.2&&(_=Math.PI/2),{data:m,width:t,height:n,dominant:_}},jo=e=>{let t=Math.max(2,Math.round(320*e.height/Math.max(1,e.width))),n=document.createElement(`canvas`);n.width=320,n.height=t;let r=n.getContext(`2d`,{willReadFrequently:!0});if(!r)throw Error(`2d context unavailable`);return r.drawImage(e,0,0,320,t),Ao(r.getImageData(0,0,320,t).data,320,t)},Mo=12,No=(e,t)=>{let n=Ne(e);return n?[n.r/255,n.g/255,n.b/255]:t},Po=e=>({back:No(e.backgroundColor,[0,0,0]),front:No(e.accentColor,[1,1,1]),highlight:No(e.primaryColor,[1,1,1])}),Fo=({sourceUrl:e,tuning:t,theme:n,isDaylight:r,paused:i=!1,staticMode:a=!1})=>{let o=Ot(),s=(0,N.useRef)(null),c=(0,N.useRef)(null),l=(0,N.useRef)(null),u=(0,N.useRef)(null),d=(0,N.useRef)(0),[f,p]=(0,N.useState)(!1),[m,h]=(0,N.useState)(0),g=a?0:t.asciiMotion,_=(0,N.useRef)({motion:g,themeColors:!t.asciiOriginalColors,invert:io(t.asciiInverted,t.asciiOriginalColors,r),palette:Po(n),scale:t.asciiScale});_.current={motion:g,themeColors:!t.asciiOriginalColors,invert:io(t.asciiInverted,t.asciiOriginalColors,r),palette:Po(n),scale:t.asciiScale};let v=(0,N.useRef)(()=>{let e=_.current;u.current?.draw({...e,t:d.current})}).current,y=(0,N.useRef)(()=>{let e=s.current,t=l.current,n=u.current;if(!e||!t||!n)return;let r=window.devicePixelRatio||1,i=Math.max(1,Math.round(_.current.scale*r)),a=Math.ceil(e.clientWidth*r/i),o=Math.ceil(e.clientHeight*r/i);a<1||o<1||(t.style.width=`${a*i/r}px`,t.style.height=`${o*i/r}px`,(t.width!==a||t.height!==o)&&n.resize(a,o),v())}).current;return(0,N.useEffect)(()=>{let e=c.current;if(!e)return;let t=document.createElement(`canvas`);t.className=`absolute left-0 top-0`,t.style.imageRendering=`pixelated`,e.appendChild(t),l.current=t;let n=null;try{n=Eo(t)}catch(e){console.warn(`[nomand-ascii] renderer failed`,e)}if(!n){t.remove(),l.current=null,o();return}u.current=n;let r=e=>{e.preventDefault(),p(!1)},i=()=>h(e=>e+1);t.addEventListener(`webglcontextlost`,r),t.addEventListener(`webglcontextrestored`,i);let a=new ResizeObserver(()=>y());return s.current&&a.observe(s.current),y(),()=>{a.disconnect(),t.removeEventListener(`webglcontextlost`,r),t.removeEventListener(`webglcontextrestored`,i),u.current=null,l.current=null,n.dispose(),t.remove()}},[m,o,y]),(0,N.useEffect)(()=>{let t=!1;p(!1);let n=new Image;return n.crossOrigin=`anonymous`,n.decoding=`async`,n.onload=()=>{if(t)return;let e=u.current;if(!e){o();return}try{e.setImage(n,jo(n))}catch(e){console.warn(`[nomand-ascii] picture unreadable`,e),o();return}y(),p(!0),o()},n.onerror=()=>{t||o()},n.src=e,()=>{t=!0,n.onload=null,n.onerror=null}},[e,m,o,y]),(0,N.useEffect)(()=>{y()},[t.asciiScale,y]),(0,N.useEffect)(()=>{v()}),(0,N.useEffect)(()=>{if(!f||i||g<=0)return;let e=0,t=0,n=performance.now()-d.current*Mo*1e3,r=i=>{e=requestAnimationFrame(r),!(i-t<31.333333333333336)&&(t=i,d.current=(i-n)/1e3/Mo%1,v())};return e=requestAnimationFrame(r),()=>cancelAnimationFrame(e)},[f,i,g,v]),(0,P.jsx)(`div`,{ref:s,className:`absolute inset-0 overflow-hidden`,style:{backgroundColor:n.backgroundColor},children:(0,P.jsx)(`div`,{ref:c,className:`absolute inset-0`,style:{opacity:+!!f}})})},Io=(e,t)=>{let n=Ot();(0,N.useEffect)(()=>{if(t===null){n();return}let r=0,i=()=>{r=requestAnimationFrame(e.current?.paperShaderMount?n:i)};return i(),()=>cancelAnimationFrame(r)},[e,t,n])},Lo=(e,t,n)=>n.imageSource===`uploaded-global`?t?.url??e:e??t?.url,Ro=({tuning:e,theme:t})=>e.overlayEnabled&&e.overlayOpacity>0?(0,P.jsx)(`div`,{className:`absolute inset-0`,style:{backgroundColor:t.backgroundColor,opacity:e.overlayOpacity}}):null,zo=({coverUrl:e,monetBackgroundImage:t,tuning:n,theme:r,isDaylight:i})=>{let a={...ge,...n},o=Lo(e,t,a),s=(0,N.useRef)(null);return Io(s,o?`${o}:${a.effect}`:null),o?(0,P.jsxs)(`div`,{className:`absolute inset-0 z-0 overflow-hidden`,style:{backgroundColor:r.backgroundColor,pointerEvents:`none`},children:[(()=>{let e={width:`100%`,height:`100%`,ref:s,image:o,fit:`cover`,minPixelRatio:1,maxPixelCount:2073600,webGlContextAttributes:Or,style:{width:`100%`,height:`100%`}};switch(a.effect){case`fluted-glass`:return(0,P.jsx)(nr,{...e,colorBack:r.backgroundColor,colorShadow:r.secondaryColor,colorHighlight:r.primaryColor,shadows:.25,size:a.flutedGlassSize,distortion:a.flutedGlassDistortion,blur:a.flutedGlassBlur,shape:`lines`,distortionShape:`prism`,highlights:.1,edges:.25},`${o}:fluted-glass`);case`paper-texture`:return(0,P.jsx)(tr,{...e,...Qa,colorFront:r.accentColor,colorBack:r.backgroundColor,contrast:a.paperTextureContrast,roughness:a.paperTextureRoughness,fiber:a.paperTextureFiber,scale:oo(a.paperTextureRoughness,a.paperTextureFiber)},`${o}:paper-texture`);case`halftone-dots`:return(0,P.jsx)(ar,{...e,colorBack:r.backgroundColor,colorFront:r.accentColor,size:a.halftoneDotsSize,radius:a.halftoneDotsRadius,contrast:a.halftoneDotsContrast,originalColors:a.halftoneDotsOriginalColors,inverted:ao(a.halftoneDotsInverted,a.halftoneDotsOriginalColors,i),grid:`hex`,type:`gooey`,grainMixer:.12,grainOverlay:.06,grainSize:.5},`${o}:halftone-dots`);case`lens-distortion`:return(0,P.jsx)(ir,{...e,...$a,spread:a.lensDistortionSpread,dispersion:a.lensDistortionDispersion,lensBulge:a.lensDistortionBulge,scale:so(a.lensDistortionBulge,a.lensDistortionSpread)},`${o}:lens-distortion`);default:return(0,P.jsx)(rr,{...e,colorBack:r.backgroundColor,colorFront:r.accentColor,colorHighlight:r.primaryColor,originalColors:a.originalColors,inverted:io(a.inverted,a.originalColors,i),type:a.ditheringType,size:a.size,colorSteps:a.colorSteps},`${o}:dithering`)}})(),(0,P.jsx)(Ro,{tuning:a,theme:r})]}):(0,P.jsx)(`div`,{className:`absolute inset-0 z-0`,style:{backgroundColor:r.backgroundColor}})},Bo=N.memo(e=>{let t={...ge,...e.tuning},n=Lo(e.coverUrl,e.monetBackgroundImage,t);return t.effect!==`ascii`||!n?(0,P.jsx)(zo,{...e}):(0,P.jsxs)(`div`,{className:`absolute inset-0 z-0 overflow-hidden`,style:{backgroundColor:e.theme.backgroundColor,pointerEvents:`none`},children:[(0,P.jsx)(Fo,{sourceUrl:n,tuning:t,theme:e.theme,isDaylight:e.isDaylight,paused:e.paused,staticMode:e.staticMode}),(0,P.jsx)(Ro,{tuning:t,theme:e.theme})]})}),Vo=e=>`${e} px`,Ho=({t:e,tuning:t,onTuningChange:n,onSliderPointerDown:r,onSliderCommit:i})=>{let a={onDragStart:r,onDragEnd:i};return(0,P.jsxs)(P.Fragment,{children:[(0,P.jsx)(E,{...a,label:e(`options.nomandBackgroundAsciiScale`),value:t.asciiScale,min:1,max:4,step:.5,format:Vo,onChange:e=>n?.({asciiScale:e})}),(0,P.jsx)(E,{...a,label:e(`options.nomandBackgroundAsciiMotion`),value:t.asciiMotion,min:0,max:1.5,step:.05,format:x,onChange:e=>n?.({asciiMotion:e})}),(0,P.jsx)(S,{label:e(`options.nomandBackgroundOriginalColors`),checked:t.asciiOriginalColors,onChange:e=>n?.({asciiOriginalColors:e})}),!t.asciiOriginalColors&&(0,P.jsx)(S,{label:e(`options.nomandBackgroundInverted`),checked:t.asciiInverted,onChange:e=>n?.({asciiInverted:e})})]})},Uo=[`2x2`,`4x4`,`8x8`],Wo=({t:e,tuning:t,onTuningChange:n,onSliderPointerDown:r,onSliderCommit:i})=>{let o={onDragStart:r,onDragEnd:i};return(0,P.jsxs)(P.Fragment,{children:[(0,P.jsx)(a,{label:e(`options.nomandBackgroundDitheringType`),children:(0,P.jsx)(D,{value:t.ditheringType,options:Uo.map(e=>({value:e,label:e})),onChange:e=>n?.({ditheringType:e})})}),(0,P.jsx)(E,{...o,label:e(`options.nomandBackgroundSize`),value:t.size,min:.5,max:20,step:.5,format:e=>e.toFixed(1),onChange:e=>n?.({size:e})}),(0,P.jsx)(E,{...o,label:e(`options.nomandBackgroundColorSteps`),value:t.colorSteps,min:1,max:7,step:1,format:e=>String(Math.round(e)),onChange:e=>n?.({colorSteps:e})}),(0,P.jsx)(S,{label:e(`options.nomandBackgroundOriginalColors`),checked:t.originalColors,onChange:e=>n?.({originalColors:e})}),(0,P.jsx)(S,{label:e(`options.nomandBackgroundInverted`),checked:t.inverted,onChange:e=>n?.({inverted:e})})]})},Go=e=>e.toFixed(2),Ko=({t:e,tuning:t,onTuningChange:n,onSliderPointerDown:r,onSliderCommit:i})=>{let a={onDragStart:r,onDragEnd:i};return(0,P.jsxs)(P.Fragment,{children:[(0,P.jsx)(E,{...a,label:e(`options.nomandBackgroundFlutedGlassSize`),value:t.flutedGlassSize,min:.1,max:1,step:.05,format:Go,onChange:e=>n?.({flutedGlassSize:e})}),(0,P.jsx)(E,{...a,label:e(`options.nomandBackgroundFlutedGlassDistortion`),value:t.flutedGlassDistortion,min:0,max:1,step:.05,format:w,onChange:e=>n?.({flutedGlassDistortion:e})}),(0,P.jsx)(E,{...a,label:e(`options.nomandBackgroundFlutedGlassBlur`),value:t.flutedGlassBlur,min:0,max:1,step:.01,format:w,onChange:e=>n?.({flutedGlassBlur:e})})]})},qo=({t:e,tuning:t,onTuningChange:n,onSliderPointerDown:r,onSliderCommit:i})=>{let a={onDragStart:r,onDragEnd:i};return(0,P.jsxs)(P.Fragment,{children:[(0,P.jsx)(E,{...a,label:e(`options.nomandBackgroundHalftoneDotsSize`),value:t.halftoneDotsSize,min:.1,max:1,step:.05,format:Go,onChange:e=>n?.({halftoneDotsSize:e})}),(0,P.jsx)(E,{...a,label:e(`options.nomandBackgroundHalftoneDotsRadius`),value:t.halftoneDotsRadius,min:.1,max:2,step:.05,format:Go,onChange:e=>n?.({halftoneDotsRadius:e})}),(0,P.jsx)(E,{...a,label:e(`options.nomandBackgroundHalftoneDotsContrast`),value:t.halftoneDotsContrast,min:0,max:1,step:.05,format:w,onChange:e=>n?.({halftoneDotsContrast:e})}),(0,P.jsx)(S,{label:e(`options.nomandBackgroundOriginalColors`),checked:t.halftoneDotsOriginalColors,onChange:e=>n?.({halftoneDotsOriginalColors:e})}),(0,P.jsx)(S,{label:e(`options.nomandBackgroundInverted`),checked:t.halftoneDotsInverted,onChange:e=>n?.({halftoneDotsInverted:e})})]})},Jo=({t:e,tuning:t,onTuningChange:n,onSliderPointerDown:r,onSliderCommit:i})=>{let a={onDragStart:r,onDragEnd:i};return(0,P.jsxs)(P.Fragment,{children:[(0,P.jsx)(E,{...a,label:e(`options.nomandBackgroundLensDistortionSpread`),value:t.lensDistortionSpread,min:0,max:1,step:.05,format:w,onChange:e=>n?.({lensDistortionSpread:e})}),(0,P.jsx)(E,{...a,label:e(`options.nomandBackgroundLensDistortionBulge`),value:t.lensDistortionBulge,min:-1,max:1,step:.05,format:Go,onChange:e=>n?.({lensDistortionBulge:e})}),(0,P.jsx)(E,{...a,label:e(`options.nomandBackgroundLensDistortionDispersion`),value:t.lensDistortionDispersion,min:0,max:1,step:.05,format:w,onChange:e=>n?.({lensDistortionDispersion:e})})]})},Yo=({t:e,tuning:t,onTuningChange:n,onSliderPointerDown:r,onSliderCommit:i})=>{let a={onDragStart:r,onDragEnd:i};return(0,P.jsxs)(P.Fragment,{children:[(0,P.jsx)(E,{...a,label:e(`options.nomandBackgroundPaperTextureContrast`),value:t.paperTextureContrast,min:0,max:1,step:.01,format:w,onChange:e=>n?.({paperTextureContrast:e})}),(0,P.jsx)(E,{...a,label:e(`options.nomandBackgroundPaperTextureRoughness`),value:t.paperTextureRoughness,min:0,max:1,step:.01,format:w,onChange:e=>n?.({paperTextureRoughness:e})}),(0,P.jsx)(E,{...a,label:e(`options.nomandBackgroundPaperTextureFiber`),value:t.paperTextureFiber,min:0,max:1,step:.05,format:w,onChange:e=>n?.({paperTextureFiber:e})})]})},Xo={id:`bg-nomand-effect`,titleKey:`options.nomandBackgroundEffect`},Zo=[`dithering`,`fluted-glass`,`paper-texture`,`halftone-dots`,`lens-distortion`,`ascii`],Qo={dithering:`options.nomandBackgroundEffectDithering`,"fluted-glass":`options.nomandBackgroundEffectFlutedGlass`,"paper-texture":`options.nomandBackgroundEffectPaperTexture`,"halftone-dots":`options.nomandBackgroundEffectHalftoneDots`,"lens-distortion":`options.nomandBackgroundEffectLensDistortion`,ascii:`options.nomandBackgroundEffectAscii`},$o={dithering:{backgroundImage:`conic-gradient(var(--st-t2) 25%, transparent 0 50%, var(--st-t2) 0 75%, transparent 0)`,backgroundSize:`8px 8px`},"fluted-glass":{backgroundImage:`repeating-linear-gradient(90deg, transparent 0 2px, var(--st-t2) 5px, transparent 8px)`},"paper-texture":{backgroundImage:`repeating-linear-gradient(37deg, transparent 0 3px, var(--st-t3) 3px 4px), repeating-linear-gradient(-58deg, transparent 0 5px, var(--st-t3) 5px 6px)`},"halftone-dots":{backgroundImage:`radial-gradient(var(--st-t2) 32%, transparent 36%)`,backgroundSize:`8px 8px`},"lens-distortion":{backgroundImage:`radial-gradient(circle at 50% 50%, transparent 0 22%, var(--st-t2) 24% 28%, transparent 30% 46%, var(--st-t3) 48% 52%, transparent 54%)`},ascii:{backgroundImage:`repeating-linear-gradient(60deg, transparent 0 3px, var(--st-t2) 3px 4px, transparent 4px 7px)`,backgroundSize:`7px 9px`}},es=e=>(0,P.jsx)(`span`,{className:`absolute inset-0`,style:$o[e]}),ts=e=>{let{t,tuning:n}=e;return(0,P.jsxs)(b,{def:Xo,children:[(0,P.jsx)(a,{below:(0,P.jsx)(v,{className:`-mx-4`,columns:3,label:t(`options.nomandBackgroundEffect`),value:n.effect,options:Zo.map(e=>({value:e,label:t(Qo[e])})),picture:es,onChange:t=>e.onTuningChange?.({effect:t})})}),n.effect===`dithering`&&(0,P.jsx)(Wo,{...e}),n.effect===`fluted-glass`&&(0,P.jsx)(Ko,{...e}),n.effect===`paper-texture`&&(0,P.jsx)(Yo,{...e}),n.effect===`halftone-dots`&&(0,P.jsx)(qo,{...e}),n.effect===`lens-distortion`&&(0,P.jsx)(Jo,{...e}),n.effect===`ascii`&&(0,P.jsx)(Ho,{...e})]})},ns={id:`bg-nomand`,titleKey:`options.nomandBackgroundSettings`},rs=({t:e,tuning:t,onTuningChange:n,monetBackgroundImage:r,onUploadMonetBackgroundImage:i,onClearMonetBackgroundImage:o,isLoadingMonetBackgroundImage:s=!1,onSliderPointerDown:l,onSliderCommit:u})=>{let d={...ge,...t},f=(0,N.useRef)(null),[p,m]=(0,N.useState)(``),h=e=>{n?.({imageSource:e})},g=async t=>{if(!t.length||!i)return;let n=await i(t);m(n.ok?e(`options.nomandBackgroundUploadSuccess`):n.error??e(`options.nomandBackgroundUploadFailed`)),n.ok&&h(`uploaded-global`)};return(0,P.jsxs)(P.Fragment,{children:[(0,P.jsxs)(b,{def:ns,children:[(0,P.jsx)(a,{label:e(`options.nomandBackgroundSource`),children:(0,P.jsx)(D,{value:d.imageSource,options:[{value:`cover-derived`,label:e(`options.monetBackgroundSourceCover`)},{value:`uploaded-global`,label:e(`options.monetBackgroundSourceUploaded`),disabled:!r&&!s}],onChange:h})}),(0,P.jsxs)(a,{label:e(`options.monetUploadBackground`),hint:p||r?.name||`-`,children:[(0,P.jsx)(y,{icon:Ce,disabled:s||!i,onClick:()=>f.current?.click(),children:e(`options.monetUploadBackground`)}),(0,P.jsx)(y,{icon:Oe,disabled:!r||!o,onClick:()=>void o?.(),children:e(`options.monetClearBackground`)}),(0,P.jsx)(`input`,{ref:f,type:`file`,accept:`image/png,image/jpeg,image/webp,image/gif`,className:`hidden`,onChange:e=>{g(Array.from(e.target.files??[])),e.target.value=``}})]}),(0,P.jsx)(S,{label:e(`options.nomandBackgroundOverlay`),note:e(`options.nomandBackgroundOverlayDesc`),checked:d.overlayEnabled,onChange:e=>n?.({overlayEnabled:e})}),(0,P.jsx)(c,{when:d.overlayEnabled,children:(0,P.jsx)(E,{sub:!0,label:e(`options.nomandBackgroundOverlayOpacity`),value:d.overlayOpacity,min:0,max:1,step:.05,format:w,onChange:e=>n?.({overlayOpacity:e}),onDragStart:l,onDragEnd:u})})]}),(0,P.jsx)(ts,{t:e,tuning:d,onTuningChange:n,onSliderPointerDown:l,onSliderCommit:u})]})},is=e({default:()=>ss}),as={"cover-derived":`options.monetBackgroundSourceCover`,"uploaded-global":`options.monetBackgroundSourceUploaded`},os=e=>e&&Ua(e),ss=St({mode:`nomand`,order:30,labelKey:`options.visualizerBackgroundModeNomand`,labelFallback:`Nomand`,glyph:(0,P.jsxs)(P.Fragment,{children:[(0,P.jsx)(`rect`,{x:`4`,y:`4`,width:`6.5`,height:`6.5`,rx:`0.8`}),(0,P.jsx)(`rect`,{x:`13.5`,y:`4`,width:`6.5`,height:`6.5`,rx:`0.8`,opacity:`0.45`}),(0,P.jsx)(`rect`,{x:`4`,y:`13.5`,width:`6.5`,height:`6.5`,rx:`0.8`,opacity:`0.45`}),(0,P.jsx)(`rect`,{x:`13.5`,y:`13.5`,width:`6.5`,height:`6.5`,rx:`0.8`})]}),command:{title:`Background: Nomand`,description:`Switch background to theme-colored image dithering`,keywords:[`nomand`,`dithering`,`dither`,`shader background`,`漫游`,`像素画`,`像素画背景`,`抖动背景`,`网点背景`,`主题色背景`]},song:({config:e,coverUrl:t})=>[Lo(os(t),e?.customImage,{...ge,...e?.nomand?.tuning})??null],render:({config:e,coverUrl:t,theme:n,isDaylight:r,paused:i,staticMode:a})=>(0,P.jsx)(Bo,{coverUrl:os(t),monetBackgroundImage:e?.customImage,tuning:e?.nomand?.tuning,theme:n,isDaylight:r,paused:i,staticMode:a}),renderSettingsPanel:({config:e,actions:t,...n})=>(0,P.jsx)(rs,{...n,tuning:e?.nomand?.tuning??ge,onTuningChange:t?.nomand?.onTuningChange,monetBackgroundImage:e?.customImage,onUploadMonetBackgroundImage:t?.customImage?.onUpload,onClearMonetBackgroundImage:t?.customImage?.onClear,isLoadingMonetBackgroundImage:t?.customImage?.isLoading}),renderQuickControls:({config:e,actions:t,t:n})=>{let r=e?.nomand?.tuning??ge,i=e=>t?.nomand?.onTuningChange?.(e),a=r.imageSource,o=n(as[a]),s=!!e?.customImage,c=n(Qo[r.effect]);return(0,P.jsxs)(P.Fragment,{children:[(0,P.jsx)(Ee,{label:o,title:`${n(`options.nomandBackgroundSource`)}: ${o}`,disabled:!s&&a===`cover-derived`,onClick:()=>i({imageSource:s&&a===`cover-derived`?`uploaded-global`:`cover-derived`})}),(0,P.jsx)(Ee,{label:c,title:`${n(`options.nomandBackgroundEffect`)}: ${c}`,onClick:()=>i({effect:ye(Zo,r.effect)})}),(0,P.jsx)(Se,{active:r.overlayEnabled,label:n(`options.nomandBackgroundOverlay`),onToggle:()=>i({overlayEnabled:!r.overlayEnabled}),children:(0,P.jsx)(_t,{size:14})})]})},resetSettings:e=>e?.nomand?.onResetTuning?.()}),cs=5120,ls=5121,us=5122,ds=5123,fs=5124,ps=5125,ms=5126,hs=32819,gs=32820,_s=33635,vs=5131,ys=33640,bs=35899,xs=35902,Ss=36269,Cs=34042,ws={};{let e=ws;e[cs]=Int8Array,e[ls]=Uint8Array,e[us]=Int16Array,e[ds]=Uint16Array,e[fs]=Int32Array,e[ps]=Uint32Array,e[ms]=Float32Array,e[hs]=Uint16Array,e[gs]=Uint16Array,e[_s]=Uint16Array,e[vs]=Uint16Array,e[ys]=Uint32Array,e[bs]=Uint32Array,e[xs]=Uint32Array,e[Ss]=Uint32Array,e[Cs]=Uint32Array}function Ts(e){if(e instanceof Int8Array)return cs;if(e instanceof Uint8Array||e instanceof Uint8ClampedArray)return ls;if(e instanceof Int16Array)return us;if(e instanceof Uint16Array)return ds;if(e instanceof Int32Array)return fs;if(e instanceof Uint32Array)return ps;if(e instanceof Float32Array)return ms;throw Error(`unsupported typed array type`)}function Es(e){if(e===Int8Array)return cs;if(e===Uint8Array||e===Uint8ClampedArray)return ls;if(e===Int16Array)return us;if(e===Uint16Array)return ds;if(e===Int32Array)return fs;if(e===Uint32Array)return ps;if(e===Float32Array)return ms;throw Error(`unsupported typed array type`)}function Ds(e){let t=ws[e];if(!t)throw Error(`unknown gl type`);return t}var Os=typeof SharedArrayBuffer<`u`?function(e){return e&&e.buffer&&(e.buffer instanceof ArrayBuffer||e.buffer instanceof SharedArrayBuffer)}:function(e){return e&&e.buffer&&e.buffer instanceof ArrayBuffer};function ks(...e){console.error(...e)}function As(...e){console.warn(...e)}var js=new Map;function Ms(e,t){if(!e||typeof e!=`object`)return!1;let n=js.get(t);n||(n=new WeakMap,js.set(t,n));let r=n.get(e);if(r===void 0){let i=Object.prototype.toString.call(e);r=i.substring(8,i.length-1)===t,n.set(e,r)}return r}function Ns(e,t){return typeof WebGLBuffer<`u`&&Ms(t,`WebGLBuffer`)}function Ps(e,t){return typeof WebGLTexture<`u`&&Ms(t,`WebGLTexture`)}var Fs=35044,Is=34962,Ls=34963,Rs=34660,zs=5120,Bs=5121,Vs=5122,Hs=5123,Us=5124,Ws=5125,Gs=5126,Ks={attribPrefix:``};function qs(e,t,n,r,i){e.bindBuffer(t,n),e.bufferData(t,r,i||Fs)}function Js(e,t,n,r){if(Ns(e,t))return t;n||=Is;let i=e.createBuffer();return qs(e,n,i,t,r),i}function Ys(e){return e===`indices`}function Xs(e){return e===Int8Array||e===Uint8Array}function Zs(e){return e.length?e:e.data}var Qs=/coord|texture/i,$s=/color|colour/i;function ec(e,t){let n;if(n=Qs.test(e)?2:$s.test(e)?4:3,t%n>0)throw Error(`Can not guess numComponents for attribute '${e}'. Tried ${n} but ${t} values is not evenly divisible by ${n}. You should specify it.`);return n}function tc(e,t,n){return e.numComponents||e.size||ec(t,n||Zs(e).length)}function nc(e,t){if(Os(e))return e;if(Os(e.data))return e.data;Array.isArray(e)&&(e={data:e});let n=e.type?ic(e.type):void 0;return n||=Ys(t)?Uint16Array:Float32Array,new n(e.data)}function rc(e){return typeof e==`number`?e:e?Es(e):Gs}function ic(e){return typeof e==`number`?Ds(e):e||Float32Array}function ac(e,t){return{buffer:t.buffer,numValues:24,type:rc(t.type),arrayType:ic(t.type)}}function oc(e,t){let n=t.data||t,r=ic(t.type),i=n*r.BYTES_PER_ELEMENT,a=e.createBuffer();return e.bindBuffer(Is,a),e.bufferData(Is,i,t.drawType||Fs),{buffer:a,numValues:n,type:Es(r),arrayType:r}}function sc(e,t,n){let r=nc(t,n);return{arrayType:r.constructor,buffer:Js(e,r,void 0,t.drawType),type:Ts(r),numValues:0}}function cc(e,t){let n={};return Object.keys(t).forEach(function(r){if(!Ys(r)){let i=t[r],a=i.attrib||i.name||i.attribName||Ks.attribPrefix+r;if(i.value){if(!Array.isArray(i.value)&&!Os(i.value))throw Error(`array.value is not array or typedarray`);n[a]={value:i.value}}else{let t;t=i.buffer&&i.buffer instanceof WebGLBuffer?ac:typeof i==`number`||typeof i.data==`number`?oc:sc;let{buffer:o,type:s,numValues:c,arrayType:l}=t(e,i,r),u=i.normalize===void 0?Xs(l):i.normalize,d=tc(i,r,c);n[a]={buffer:o,numComponents:d,type:s,normalize:u,stride:i.stride||0,offset:i.offset||0,divisor:i.divisor===void 0?void 0:i.divisor,drawType:i.drawType}}}}),e.bindBuffer(Is,null),n}function lc(e,t){return t===zs||t===Bs?1:t===Vs||t===Hs?2:t===Us||t===Ws||t===Gs?4:0}var uc=[`position`,`positions`,`a_position`];function dc(e,t){let n,r=0;for(;r<uc.length&&(n=uc[r],!(n in t||(n=Ks.attribPrefix+n,n in t)));++r);r===uc.length&&(n=Object.keys(t)[0]);let i=t[n];if(!i.buffer)return 1;e.bindBuffer(Is,i.buffer);let a=e.getBufferParameter(Is,Rs);e.bindBuffer(Is,null);let o=a/lc(e,i.type),s=i.numComponents||i.size,c=o/s;if(c%1!=0)throw Error(`numComponents ${s} not correct for length ${length}`);return c}function fc(e,t,n){let r=cc(e,t),i=Object.assign({},n||{});i.attribs=Object.assign({},n?n.attribs:{},r);let a=t.indices;if(a){let t=nc(a,`indices`);i.indices=Js(e,t,Ls),i.numElements=t.length,i.elementType=Ts(t)}else i.numElements||=dc(e,i.attribs);return i}function pc(e){return!!e.texStorage2D}var mc=function(){let e={},t={};function n(n){let r=n.constructor.name;if(!e[r]){for(let e in n)if(typeof n[e]==`number`){let r=t[n[e]];t[n[e]]=r?`${r} | ${e}`:e}e[r]=!0}}return function(e,r){return n(e),t[r]||(typeof r==`number`?`0x${r.toString(16)}`:r)}}();new Uint8Array([128,192,255,255]);var hc=6406,gc=6407,_c=6408,vc=6409,yc=6410,bc=6402,xc=34041,Sc=33319,Cc=33320,wc=6403,Tc=36244,Ec=36248,Dc=36249,Oc={};{let e=Oc;e[hc]={numColorComponents:1},e[vc]={numColorComponents:1},e[yc]={numColorComponents:2},e[gc]={numColorComponents:3},e[_c]={numColorComponents:4},e[wc]={numColorComponents:1},e[Tc]={numColorComponents:1},e[Sc]={numColorComponents:2},e[Cc]={numColorComponents:2},e[gc]={numColorComponents:3},e[Ec]={numColorComponents:3},e[_c]={numColorComponents:4},e[Dc]={numColorComponents:4},e[bc]={numColorComponents:1},e[xc]={numColorComponents:2}}var kc=ks;function Ac(e){return typeof document<`u`&&document.getElementById?document.getElementById(e):null}var jc=33984,Mc=34962,Nc=34963,Pc=35713,Fc=35714,Ic=35632,Lc=35633,Rc=35981,zc=35718,Bc=35721,Vc=35971,Hc=35382,Uc=35396,Wc=35398,Gc=35392,Kc=35395,qc=5126,Jc=35664,Yc=35665,Xc=35666,Zc=5124,Qc=35667,$c=35668,el=35669,tl=35670,nl=35671,rl=35672,il=35673,al=35674,ol=35675,sl=35676,cl=35678,ll=35680,ul=35679,dl=35682,fl=35685,pl=35686,ml=35687,hl=35688,gl=35689,_l=35690,vl=36289,yl=36292,bl=36293,xl=5125,Sl=36294,Cl=36295,wl=36296,Tl=36298,El=36299,Dl=36300,Ol=36303,kl=36306,Al=36307,jl=36308,Ml=36311,Nl=3553,Pl=34067,Fl=32879,Il=35866,J={};function Ll(e,t){return J[t].bindPoint}function Rl(e,t){return function(n){e.uniform1f(t,n)}}function zl(e,t){return function(n){e.uniform1fv(t,n)}}function Bl(e,t){return function(n){e.uniform2fv(t,n)}}function Vl(e,t){return function(n){e.uniform3fv(t,n)}}function Hl(e,t){return function(n){e.uniform4fv(t,n)}}function Ul(e,t){return function(n){e.uniform1i(t,n)}}function Wl(e,t){return function(n){e.uniform1iv(t,n)}}function Gl(e,t){return function(n){e.uniform2iv(t,n)}}function Kl(e,t){return function(n){e.uniform3iv(t,n)}}function ql(e,t){return function(n){e.uniform4iv(t,n)}}function Jl(e,t){return function(n){e.uniform1ui(t,n)}}function Yl(e,t){return function(n){e.uniform1uiv(t,n)}}function Xl(e,t){return function(n){e.uniform2uiv(t,n)}}function Zl(e,t){return function(n){e.uniform3uiv(t,n)}}function Ql(e,t){return function(n){e.uniform4uiv(t,n)}}function $l(e,t){return function(n){e.uniformMatrix2fv(t,!1,n)}}function eu(e,t){return function(n){e.uniformMatrix3fv(t,!1,n)}}function tu(e,t){return function(n){e.uniformMatrix4fv(t,!1,n)}}function nu(e,t){return function(n){e.uniformMatrix2x3fv(t,!1,n)}}function ru(e,t){return function(n){e.uniformMatrix3x2fv(t,!1,n)}}function iu(e,t){return function(n){e.uniformMatrix2x4fv(t,!1,n)}}function au(e,t){return function(n){e.uniformMatrix4x2fv(t,!1,n)}}function ou(e,t){return function(n){e.uniformMatrix3x4fv(t,!1,n)}}function su(e,t){return function(n){e.uniformMatrix4x3fv(t,!1,n)}}function Y(e,t,n,r){let i=Ll(e,t);return pc(e)?function(t){let a,o;!t||Ps(e,t)?(a=t,o=null):(a=t.texture,o=t.sampler),e.uniform1i(r,n),e.activeTexture(jc+n),e.bindTexture(i,a),e.bindSampler(n,o)}:function(t){e.uniform1i(r,n),e.activeTexture(jc+n),e.bindTexture(i,t)}}function X(e,t,n,r,i){let a=Ll(e,t),o=new Int32Array(i);for(let e=0;e<i;++e)o[e]=n+e;return pc(e)?function(t){e.uniform1iv(r,o),t.forEach(function(t,r){e.activeTexture(jc+o[r]);let i,s;!t||Ps(e,t)?(i=t,s=null):(i=t.texture,s=t.sampler),e.bindSampler(n,s),e.bindTexture(a,i)})}:function(t){e.uniform1iv(r,o),t.forEach(function(t,n){e.activeTexture(jc+o[n]),e.bindTexture(a,t)})}}J[qc]={Type:Float32Array,size:4,setter:Rl,arraySetter:zl},J[Jc]={Type:Float32Array,size:8,setter:Bl,cols:2},J[Yc]={Type:Float32Array,size:12,setter:Vl,cols:3},J[Xc]={Type:Float32Array,size:16,setter:Hl,cols:4},J[Zc]={Type:Int32Array,size:4,setter:Ul,arraySetter:Wl},J[Qc]={Type:Int32Array,size:8,setter:Gl,cols:2},J[$c]={Type:Int32Array,size:12,setter:Kl,cols:3},J[el]={Type:Int32Array,size:16,setter:ql,cols:4},J[xl]={Type:Uint32Array,size:4,setter:Jl,arraySetter:Yl},J[Sl]={Type:Uint32Array,size:8,setter:Xl,cols:2},J[Cl]={Type:Uint32Array,size:12,setter:Zl,cols:3},J[wl]={Type:Uint32Array,size:16,setter:Ql,cols:4},J[tl]={Type:Uint32Array,size:4,setter:Ul,arraySetter:Wl},J[nl]={Type:Uint32Array,size:8,setter:Gl,cols:2},J[rl]={Type:Uint32Array,size:12,setter:Kl,cols:3},J[il]={Type:Uint32Array,size:16,setter:ql,cols:4},J[al]={Type:Float32Array,size:32,setter:$l,rows:2,cols:2},J[ol]={Type:Float32Array,size:48,setter:eu,rows:3,cols:3},J[sl]={Type:Float32Array,size:64,setter:tu,rows:4,cols:4},J[fl]={Type:Float32Array,size:32,setter:nu,rows:2,cols:3},J[pl]={Type:Float32Array,size:32,setter:iu,rows:2,cols:4},J[ml]={Type:Float32Array,size:48,setter:ru,rows:3,cols:2},J[hl]={Type:Float32Array,size:48,setter:ou,rows:3,cols:4},J[gl]={Type:Float32Array,size:64,setter:au,rows:4,cols:2},J[_l]={Type:Float32Array,size:64,setter:su,rows:4,cols:3},J[cl]={Type:null,size:0,setter:Y,arraySetter:X,bindPoint:Nl},J[ll]={Type:null,size:0,setter:Y,arraySetter:X,bindPoint:Pl},J[ul]={Type:null,size:0,setter:Y,arraySetter:X,bindPoint:Fl},J[dl]={Type:null,size:0,setter:Y,arraySetter:X,bindPoint:Nl},J[vl]={Type:null,size:0,setter:Y,arraySetter:X,bindPoint:Il},J[yl]={Type:null,size:0,setter:Y,arraySetter:X,bindPoint:Il},J[bl]={Type:null,size:0,setter:Y,arraySetter:X,bindPoint:Pl},J[Tl]={Type:null,size:0,setter:Y,arraySetter:X,bindPoint:Nl},J[El]={Type:null,size:0,setter:Y,arraySetter:X,bindPoint:Fl},J[Dl]={Type:null,size:0,setter:Y,arraySetter:X,bindPoint:Pl},J[Ol]={Type:null,size:0,setter:Y,arraySetter:X,bindPoint:Il},J[kl]={Type:null,size:0,setter:Y,arraySetter:X,bindPoint:Nl},J[Al]={Type:null,size:0,setter:Y,arraySetter:X,bindPoint:Fl},J[jl]={Type:null,size:0,setter:Y,arraySetter:X,bindPoint:Pl},J[Ml]={Type:null,size:0,setter:Y,arraySetter:X,bindPoint:Il};function cu(e,t){return function(n){if(n.value)switch(e.disableVertexAttribArray(t),n.value.length){case 4:e.vertexAttrib4fv(t,n.value);break;case 3:e.vertexAttrib3fv(t,n.value);break;case 2:e.vertexAttrib2fv(t,n.value);break;case 1:e.vertexAttrib1fv(t,n.value);break;default:throw Error(`the length of a float constant value must be between 1 and 4!`)}else e.bindBuffer(Mc,n.buffer),e.enableVertexAttribArray(t),e.vertexAttribPointer(t,n.numComponents||n.size,n.type||qc,n.normalize||!1,n.stride||0,n.offset||0),e.vertexAttribDivisor&&e.vertexAttribDivisor(t,n.divisor||0)}}function Z(e,t){return function(n){if(n.value){if(e.disableVertexAttribArray(t),n.value.length===4)e.vertexAttrib4iv(t,n.value);else throw Error(`The length of an integer constant value must be 4!`)}else e.bindBuffer(Mc,n.buffer),e.enableVertexAttribArray(t),e.vertexAttribIPointer(t,n.numComponents||n.size,n.type||Zc,n.stride||0,n.offset||0),e.vertexAttribDivisor&&e.vertexAttribDivisor(t,n.divisor||0)}}function lu(e,t){return function(n){if(n.value){if(e.disableVertexAttribArray(t),n.value.length===4)e.vertexAttrib4uiv(t,n.value);else throw Error(`The length of an unsigned integer constant value must be 4!`)}else e.bindBuffer(Mc,n.buffer),e.enableVertexAttribArray(t),e.vertexAttribIPointer(t,n.numComponents||n.size,n.type||xl,n.stride||0,n.offset||0),e.vertexAttribDivisor&&e.vertexAttribDivisor(t,n.divisor||0)}}function uu(e,t,n){let r=n.size,i=n.count;return function(n){e.bindBuffer(Mc,n.buffer);let a=n.size||n.numComponents||r,o=a/i,s=n.type||qc,c=J[s].size*a,l=n.normalize||!1,u=n.offset||0,d=c/i;for(let r=0;r<i;++r)e.enableVertexAttribArray(t+r),e.vertexAttribPointer(t+r,o,s,l,c,u+d*r),e.vertexAttribDivisor&&e.vertexAttribDivisor(t+r,n.divisor||0)}}var Q={};Q[qc]={size:4,setter:cu},Q[Jc]={size:8,setter:cu},Q[Yc]={size:12,setter:cu},Q[Xc]={size:16,setter:cu},Q[Zc]={size:4,setter:Z},Q[Qc]={size:8,setter:Z},Q[$c]={size:12,setter:Z},Q[el]={size:16,setter:Z},Q[xl]={size:4,setter:lu},Q[Sl]={size:8,setter:lu},Q[Cl]={size:12,setter:lu},Q[wl]={size:16,setter:lu},Q[tl]={size:4,setter:Z},Q[nl]={size:8,setter:Z},Q[rl]={size:12,setter:Z},Q[il]={size:16,setter:Z},Q[al]={size:4,setter:uu,count:2},Q[ol]={size:9,setter:uu,count:3},Q[sl]={size:16,setter:uu,count:4};var du=/ERROR:\s*\d+:(\d+)/gi;function fu(e,t=``,n=0){let r=[...t.matchAll(du)],i=new Map(r.map((e,n)=>{let i=parseInt(e[1]),a=r[n+1],o=a?a.index:t.length,s=t.substring(e.index,o);return[i-1,s]}));return e.split(`
`).map((e,t)=>{let r=i.get(t);return`${t+1+n}: ${e}${r?`\n\n^^^ ${r}`:``}`}).join(`
`)}var pu=/^[ \t]*\n/;function mu(e){let t=0;return pu.test(e)&&(t=1,e=e.replace(pu,``)),{lineOffset:t,shaderSource:e}}function hu(e,t){return e.errorCallback(t),e.callback&&setTimeout(()=>{e.callback(`${t}\n${e.errors.join(`
`)}`)}),null}function gu(e,t,n,r){if(r||=kc,!e.getShaderParameter(n,Pc)){let i=e.getShaderInfoLog(n),{lineOffset:a,shaderSource:o}=mu(e.getShaderSource(n)),s=`${fu(o,i,a)}\nError compiling ${mc(e,t)}: ${i}`;return r(s),s}return``}function _u(e,t,n){let r,i,a;if(typeof t==`function`&&(n=t,t=void 0),typeof e==`function`)n=e,e=void 0;else if(e&&!Array.isArray(e)){let t=e;n=t.errorCallback,e=t.attribLocations,r=t.transformFeedbackVaryings,i=t.transformFeedbackMode,a=t.callback}let o=n||kc,s=[],c={errorCallback(e,...t){s.push(e),o(e,...t)},transformFeedbackVaryings:r,transformFeedbackMode:i,callback:a,errors:s};{let n={};Array.isArray(e)?e.forEach(function(e,r){n[e]=t?t[r]:r}):n=e||{},c.attribLocations=n}return c}var vu=[`VERTEX_SHADER`,`FRAGMENT_SHADER`];function yu(e,t){if(t.indexOf(`frag`)>=0)return Ic;if(t.indexOf(`vert`)>=0)return Lc}function bu(e,t,n){let r=e.getAttachedShaders(t);for(let t of r)n.has(t)||e.deleteShader(t);e.deleteProgram(t)}var xu=(e=0)=>new Promise(t=>setTimeout(t,e));function Su(e,t,n){let r=e.createProgram(),{attribLocations:i,transformFeedbackVaryings:a,transformFeedbackMode:o}=_u(n);for(let n=0;n<t.length;++n){let i=t[n];if(typeof i==`string`){let t=Ac(i),r=t?t.text:i,a=e[vu[n]];t&&t.type&&(a=yu(e,t.type)||a),i=e.createShader(a),e.shaderSource(i,mu(r).shaderSource),e.compileShader(i)}e.attachShader(r,i)}Object.entries(i).forEach(([t,n])=>e.bindAttribLocation(r,n,t));{let t=a;t&&(t.attribs&&(t=t.attribs),Array.isArray(t)||(t=Object.keys(t)),e.transformFeedbackVaryings(r,t,o||Rc))}return e.linkProgram(r),r}function Cu(e,t,n,r,i){let a=_u(n,r,i),o=new Set(t),s=Su(e,t,a);function c(e,t){let n=Tu(e,t,a.errorCallback);return n&&bu(e,t,o),n}if(a.callback){wu(e,s).then(()=>{let t=c(e,s);a.callback(t,t?void 0:s)});return}return c(e,s)?void 0:s}async function wu(e,t){let n=e.getExtension(`KHR_parallel_shader_compile`),r=n?(e,t)=>e.getProgramParameter(t,n.COMPLETION_STATUS_KHR):()=>!0,i=0;do await xu(i),i=1e3/60;while(!r(e,t))}function Tu(e,t,n){if(n||=kc,!e.getProgramParameter(t,Fc)){let r=e.getProgramInfoLog(t);return n(`Error in program linking: ${r}`),`${r}\n${e.getAttachedShaders(t).map(t=>gu(e,e.getShaderParameter(t,e.SHADER_TYPE),t,n)).filter(e=>e).join(`
`)}`}}function Eu(e,t,n,r,i){return Cu(e,t,n,r,i)}function Du(e){let t=e.name;return t.startsWith(`gl_`)||t.startsWith(`webgl_`)}var Ou=/(\.|\[|]|\w+)/g,ku=e=>e>=`0`&&e<=`9`;function Au(e,t,n,r){let i=e.split(Ou).filter(e=>e!==``),a=0,o=``;for(;;){let e=i[a++];o+=e;let s=ku(e[0]),c=s?parseInt(e):e;if(s&&(o+=i[a++]),a===i.length){n[c]=t;break}{let e=i[a++],t=e===`[`,s=n[c]||(t?[]:{});n[c]=s,n=s,r[o]=r[o]||function(e){return function(t){Pu(e,t)}}(s),o+=e}}}function ju(e,t){let n=0;function r(t,r,i){let a=r.name.endsWith(`[0]`),o=r.type,s=J[o];if(!s)throw Error(`unknown type: 0x${o.toString(16)}`);let c;if(s.bindPoint){let t=n;n+=r.size,c=a?s.arraySetter(e,o,t,i,r.size):s.setter(e,o,t,i,r.size)}else c=s.arraySetter&&a?s.arraySetter(e,i):s.setter(e,i);return c.location=i,c}let i={},a={},o=e.getProgramParameter(t,zc);for(let n=0;n<o;++n){let o=e.getActiveUniform(t,n);if(Du(o))continue;let s=o.name;s.endsWith(`[0]`)&&(s=s.substr(0,s.length-3));let c=e.getUniformLocation(t,o.name);if(c){let e=r(t,o,c);i[s]=e,Au(s,e,a,i)}}return i}function Mu(e,t){let n={},r=e.getProgramParameter(t,Vc);for(let i=0;i<r;++i){let r=e.getTransformFeedbackVarying(t,i);n[r.name]={index:i,type:r.type,size:r.size}}return n}function Nu(e,t){let n=e.getProgramParameter(t,zc),r=[],i=[];for(let a=0;a<n;++a){i.push(a),r.push({});let n=e.getActiveUniform(t,a);r[a].name=n.name}[[`UNIFORM_TYPE`,`type`],[`UNIFORM_SIZE`,`size`],[`UNIFORM_BLOCK_INDEX`,`blockNdx`],[`UNIFORM_OFFSET`,`offset`]].forEach(function(n){let a=n[0],o=n[1];e.getActiveUniforms(t,i,e[a]).forEach(function(e,t){r[t][o]=e})});let a={},o=e.getProgramParameter(t,Hc);for(let n=0;n<o;++n){let r=e.getActiveUniformBlockName(t,n),i={index:e.getUniformBlockIndex(t,r),usedByVertexShader:e.getActiveUniformBlockParameter(t,n,Uc),usedByFragmentShader:e.getActiveUniformBlockParameter(t,n,Wc),size:e.getActiveUniformBlockParameter(t,n,Gc),uniformIndices:e.getActiveUniformBlockParameter(t,n,Kc)};i.used=i.usedByVertexShader||i.usedByFragmentShader,a[r]=i}return{blockSpecs:a,uniformData:r}}function Pu(e,t){for(let n in t){let r=e[n];typeof r==`function`?r(t[n]):Pu(e[n],t[n])}}function Fu(e,...t){let n=e.uniformSetters||e,r=t.length;for(let e=0;e<r;++e){let r=t[e];if(Array.isArray(r)){let e=r.length;for(let t=0;t<e;++t)Fu(n,r[t])}else for(let e in r){let t=n[e];t&&t(r[e])}}}function Iu(e,t){let n={},r=e.getProgramParameter(t,Bc);for(let i=0;i<r;++i){let r=e.getActiveAttrib(t,i);if(Du(r))continue;let a=e.getAttribLocation(t,r.name),o=Q[r.type],s=o.setter(e,a,o);s.location=a,n[r.name]=s}return n}function Lu(e,t){for(let n in t){let r=e[n];r&&r(t[n])}}function Ru(e,t,n){n.vertexArrayObject?e.bindVertexArray(n.vertexArrayObject):(Lu(t.attribSetters||t,n.attribs),n.indices&&e.bindBuffer(Nc,n.indices))}function zu(e,t){let n=ju(e,t),r=Iu(e,t),i={program:t,uniformSetters:n,attribSetters:r,uniformLocations:Object.fromEntries(Object.entries(n).map(([e,t])=>[e,t.location])),attribLocations:Object.fromEntries(Object.entries(r).map(([e,t])=>[e,t.location]))};return pc(e)&&(i.uniformBlockSpec=Nu(e,t),i.transformFeedbackInfo=Mu(e,t)),i}var Bu=/\s|{|}|;/;function Vu(e,t,n,r,i){let a=_u(n,r,i),o=[];if(t=t.map(function(e){if(!Bu.test(e)){let t=Ac(e);if(t)e=t.text;else{let t=`no element with id: ${e}`;a.errorCallback(t),o.push(t)}}return e}),o.length)return hu(a,``);let s=a.callback;s&&(a.callback=(t,n)=>{s(t,t?void 0:zu(e,n))});let c=Eu(e,t,a);return c?zu(e,c):null}var Hu=4,Uu=5123;function Wu(e,t,n,r,i,a){n=n===void 0?Hu:n;let o=t.indices,s=t.elementType,c=r===void 0?t.numElements:r;i=i===void 0?0:i,s||o?a===void 0?e.drawElements(n,c,s===void 0?Uu:t.elementType,i):e.drawElementsInstanced(n,c,s===void 0?Uu:t.elementType,i,a):a===void 0?e.drawArrays(n,i,c):e.drawArraysInstanced(n,i,c,a)}var Gu=6402,Ku=33190,qu=36012,Ju=35056,Yu=36013,Xu=32854,Zu=32855,Qu=36194,$u=33189,ed=6401,td=36168,nd=34041,rd=36096,id=36128,ad=33306,$={};$[nd]=ad,$[ed]=id,$[td]=id,$[Gu]=rd,$[$u]=rd,$[Ku]=rd,$[qu]=rd,$[Ju]=ad,$[Yu]=ad;var od={};od[Xu]=!0,od[Zu]=!0,od[Qu]=!0,od[nd]=!0,od[$u]=!0,od[ed]=!0,od[td]=!0;var sd={addExtensionsToContext:!0},cd=/^(.*?)_/;function ld(e,t){mc(e,0);let n=e.getExtension(t);if(n){let r={},i=cd.exec(t)[1],a=`_`+i;for(let t in n){let o=n[t],s=typeof o==`function`,c=s?i:a,l=t;t.endsWith(c)&&(l=t.substring(0,t.length-c.length)),e[l]===void 0?s?e[l]=function(e){return function(){return e.apply(n,arguments)}}(o):(e[l]=o,r[l]=o):!s&&e[l]!==o&&As(l,e[l],o,t)}r.constructor={name:n.constructor.name},mc(r,0)}return n}var ud=`ANGLE_instanced_arrays.EXT_blend_minmax.EXT_color_buffer_float.EXT_color_buffer_half_float.EXT_disjoint_timer_query.EXT_disjoint_timer_query_webgl2.EXT_frag_depth.EXT_sRGB.EXT_shader_texture_lod.EXT_texture_compression_bptc.EXT_texture_compression_rgtc.EXT_texture_filter_anisotropic.OES_element_index_uint.OES_standard_derivatives.OES_texture_float.OES_texture_float_linear.OES_texture_half_float.OES_texture_half_float_linear.OES_vertex_array_object.WEBGL_color_buffer_float.WEBGL_compressed_texture_atc.WEBGL_compressed_texture_etc1.WEBGL_compressed_texture_etc.WEBGL_compressed_texture_pvrtc.WEBGL_compressed_texture_s3tc.WEBGL_compressed_texture_s3tc_srgb.WEBGL_depth_texture.WEBGL_draw_buffers`.split(`.`);function dd(e){for(let t=0;t<ud.length;++t)ld(e,ud[t])}function fd(e,t){let n=[`webgl2`,`webgl`,`experimental-webgl`],r=null;for(let i=0;i<n.length;++i)if(r=e.getContext(n[i],t),r){sd.addExtensionsToContext&&dd(r);break}return r}function pd(e,t){return fd(e,t)}function md(e,t){t||=1,t=Math.max(0,t);let n=e.clientWidth*t|0,r=e.clientHeight*t|0;return e.width!==n||e.height!==r?(e.width=n,e.height=r,!0):!1}var hd=150,gd=`
attribute float a_index;
uniform vec2 u_resolution;
uniform float u_time;
varying float v_color_type;
varying float v_intensity_base;

float hash2(vec2 p) {
  return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

void main() {
  float seed = a_index * 123.456;
  
  float speed_rand = hash2(vec2(seed, 1.1));
  float size_rand = hash2(vec2(seed, 2.2));
  float y_rand = hash2(vec2(seed, 3.3));
  float x_rand = hash2(vec2(seed, 4.4));
  float blink_rand = hash2(vec2(seed, 5.5));
  float color_type_rand = hash2(vec2(seed, 6.6));

  float aspect = u_resolution.x / u_resolution.y;
  float speed = 0.008 + speed_rand * 0.024;
  float size = 0.0006 + 0.0032 * pow(size_rand, 3.8);
  
  float y = -0.45 + y_rand * 0.9;
  
  float margin = 0.05;
  float width = aspect + margin * 2.0;
  float x = fract(x_rand + u_time * speed);
  x = x * width - (aspect * 0.5 + margin);
  
  float wave = sin(u_time * 0.3 + y_rand * 6.283) * 0.005;
  
  float ndc_x = x / (aspect * 0.5);
  float ndc_y = (y + wave) / 0.5;
  
  gl_Position = vec4(ndc_x, ndc_y, 0.0, 1.0);
  
  // Point size in pixels. 
  float pointSize = size * u_resolution.y * 3.5;
  gl_PointSize = max(2.0, pointSize);
  
  float blink = 0.3 + 0.7 * sin(u_time * (1.0 + blink_rand * 2.5) + x_rand * 6.283);
  v_intensity_base = blink;
  v_color_type = color_type_rand;
}
`,_d=`
precision mediump float;
uniform vec3 u_particle_color;
uniform vec3 u_particle_accent_color;

varying float v_color_type;
varying float v_intensity_base;

void main() {
  vec2 pc = gl_PointCoord - 0.5;
  float dist = length(pc);
  
  float alpha = smoothstep(0.5, 0.1, dist) * v_intensity_base;
  if (alpha < 0.01) discard;
  
  vec3 baseColor = v_color_type > 0.90 ? u_particle_accent_color : u_particle_color;
  
  // Pre-multiplied alpha blending
  gl_FragColor = vec4(baseColor * alpha, alpha);
}
`,vd=({theme:e,isDaylight:t,paused:n=!1,blendMs:r=0,blendProgress:i})=>{let a=(0,N.useRef)(null),o=(0,N.useRef)(null),s=(0,N.useRef)(0),c=(0,N.useRef)(null),[l,u]=Ft([e.primaryColor,e.accentColor],r,i),d=Ne(l)||(t?{r:0,g:0,b:0}:{r:255,g:255,b:255}),f=[d.r/255,d.g/255,d.b/255],p=Ne(u)||d,m=[p.r/255,p.g/255,p.b/255],h=t?[1,1,1]:[0,0,0],g=(0,N.useRef)(n),_=(0,N.useRef)(f),v=(0,N.useRef)(m),y=(0,N.useRef)(h);return g.current=n,_.current=f,v.current=m,y.current=h,(0,N.useEffect)(()=>{let e=a.current;if(!e)return;let t=pd(e,{alpha:!1,depth:!1,antialias:!1});if(!t)return;let n=Vu(t,[gd,_d],e=>{console.error(`SoraBackground twgl program error:`,e)});if(!n)return;let r=new Float32Array(hd);for(let e=0;e<hd;e++)r[e]=e;let i=fc(t,{a_index:{numComponents:1,data:r}}),l=null,u=()=>{o.current===null&&(o.current=requestAnimationFrame(d))},d=r=>{if(o.current=null,!g.current&&l!==null){let e=(r-l)/1e3;s.current+=e}l=g.current?null:r,md(e),t.viewport(0,0,t.canvas.width,t.canvas.height);let a=y.current;t.clearColor(a[0],a[1],a[2],1),t.clear(t.COLOR_BUFFER_BIT),t.enable(t.BLEND),t.blendFunc(t.ONE,t.ONE_MINUS_SRC_ALPHA);let c={u_resolution:[t.canvas.width,t.canvas.height],u_time:s.current,u_particle_color:_.current,u_particle_accent_color:v.current};t.useProgram(n.program),Ru(t,n,i),Fu(n,c),Wu(t,i,t.POINTS),g.current||u()},f=new ResizeObserver(u);return f.observe(e),c.current=u,u(),()=>{c.current=null,f.disconnect(),o.current!==null&&(cancelAnimationFrame(o.current),o.current=null),t.deleteProgram(n.program),i.attribs&&i.attribs.a_index&&i.attribs.a_index.buffer&&t.deleteBuffer(i.attribs.a_index.buffer)}},[]),(0,N.useEffect)(()=>{c.current?.()},[n,t,l,u]),(0,P.jsx)(`canvas`,{ref:a,className:`absolute inset-0 w-full h-full block pointer-events-none`,style:{width:`100%`,height:`100%`,willChange:`transform`,transform:`translateZ(0)`}})},yd={id:`bg-sora`,titleKey:`options.soraBackgroundSettings`},bd=({t:e,tuning:t,onTuningChange:n})=>(0,P.jsx)(b,{def:yd,children:(0,P.jsx)(S,{label:e(`options.soraBlank`),note:e(`options.soraBlankDesc`),checked:t.blank,onChange:e=>n?.({blank:e})})}),xd=e({default:()=>Sd}),Sd=St({mode:`sora`,order:50,labelKey:`options.visualizerBackgroundModeSora`,labelFallback:`Sora`,glyph:(0,P.jsxs)(P.Fragment,{children:[(0,P.jsx)(`path`,{d:`M12 5.5l1.2 2.9 2.9 1.2-2.9 1.2L12 13.7l-1.2-2.9-2.9-1.2 2.9-1.2z`}),(0,P.jsx)(`path`,{d:`M5.5 16.5h.01M18 15.5h.01M7 7h.01`,strokeWidth:`2.2`,opacity:`0.5`})]}),command:{title:`Background: Sora`,description:`Switch background to Sora (starry sky) layout`,keywords:[`sora`,`starry sky`,`star`,`星空`,`空`,`背景切换到 空`,`背景切换到空`,`背景切换到Sora`,`背景切换到星空`]},render:({config:e,theme:t,isDaylight:n,paused:r,staticMode:i,blendMs:a,blendProgress:o})=>(0,P.jsx)(`div`,{className:`absolute inset-0 z-0`,style:{backgroundColor:n?`#ffffff`:`#000000`},children:!e?.sora?.tuning?.blank&&(0,P.jsx)(vd,{theme:t,isDaylight:n,paused:r||i,blendMs:a,blendProgress:o})}),renderSettingsPanel:({config:e,actions:t,t:n})=>(0,P.jsx)(bd,{t:n,tuning:e?.sora?.tuning??de,onTuningChange:t?.sora?.onTuningChange}),renderQuickControls:({config:e,actions:t,t:n})=>{let r=e?.sora?.tuning??de;return(0,P.jsx)(Se,{active:r.blank,label:n(`options.soraBlank`),onToggle:()=>t?.sora?.onTuningChange?.({blank:!r.blank}),children:(0,P.jsx)(xt,{size:14})})},resetSettings:e=>e?.sora?.onResetTuning?.()}),Cd=({urlBackgroundList:e=[],urlBackgroundSelectedId:t=null})=>{let n=(0,N.useMemo)(()=>De(e.find(e=>e.id===t)),[e,t]),r=(0,N.useRef)(null),[i,a]=(0,N.useState)(!1);return(0,N.useEffect)(()=>{a(!1);let e=r.current;if(!e)return;let t=e.getBoundingClientRect();if(t.width>0&&t.height>0){a(!0);return}let n=new ResizeObserver(e=>{for(let t of e){let{width:e,height:r}=t.contentRect;e>0&&r>0&&(a(!0),n.disconnect())}});return n.observe(e),()=>{n.disconnect()}},[n]),n?.url?(0,P.jsxs)(`div`,{ref:r,className:`absolute inset-0 z-0 overflow-hidden`,children:[i&&(0,P.jsx)(`iframe`,{src:n.url,title:n.note||n.url,className:`w-full h-full border-0`,style:{pointerEvents:`none`},sandbox:`allow-scripts`,allowFullScreen:!0},n.url),(0,P.jsx)(`div`,{className:`absolute inset-0`,style:{background:`linear-gradient(to bottom, rgba(0,0,0,0.15), rgba(0,0,0,0.35))`,pointerEvents:`none`}})]}):null},wd={id:`bg-url`,titleKey:`options.urlBackgroundSettings`},Td=()=>`url-bg-${Date.now()}-${Math.random().toString(36).slice(2,8)}`,Ed=({t:e,urlBackgroundList:t=[],urlBackgroundSelectedId:n=null,onAddUrlBackgroundItem:r,onUpdateUrlBackgroundItem:i,onDeleteUrlBackgroundItem:o,onSetUrlBackgroundSelectedId:s})=>{let[c,l]=(0,N.useState)(!1),[u,d]=(0,N.useState)(null),[f,p]=(0,N.useState)(``),[m,h]=(0,N.useState)(``),g=(0,N.useCallback)(()=>{p(``),h(``),l(!1),d(null)},[]),_=(0,N.useCallback)(()=>{let e=Te(f);if(!e)return;let t={id:Td(),url:e,note:m.trim()||e};r?.(t),s?.(t.id),g()},[f,m,r,s,g]),v=(0,N.useCallback)(e=>{l(!1),d(e.id),p(e.url),h(e.note)},[]),x=(0,N.useCallback)(()=>{if(!u)return;let e=Te(f);e&&(i?.(u,{url:e,note:m.trim()||e}),g())},[u,f,m,i,g]),S=t=>(0,P.jsx)(a,{below:(0,P.jsxs)(`div`,{className:`flex flex-col gap-2 [&>input]:w-full`,children:[(0,P.jsx)(C,{type:`url`,value:f,onChange:p,placeholder:`https://example.com`}),(0,P.jsx)(C,{value:m,onChange:h,placeholder:e(`options.urlBackgroundNotePlaceholder`)}),(0,P.jsxs)(`div`,{className:`flex justify-end gap-2`,children:[(0,P.jsx)(y,{onClick:g,children:e(`ui.cancel`)}),(0,P.jsx)(y,{variant:`primary`,onClick:t,disabled:!f.trim(),children:e(`options.save`)})]})]})});return(0,P.jsxs)(b,{def:wd,foot:e(`options.urlBackgroundSettingsDesc`),children:[t.map(t=>u===t.id?(0,P.jsx)(N.Fragment,{children:S(x)},t.id):(0,P.jsxs)(a,{label:(0,P.jsxs)(`button`,{type:`button`,role:`radio`,"aria-checked":t.id===n,onClick:()=>s?.(t.id),className:`flex w-full min-w-0 items-center gap-2.5 rounded text-left`,children:[(0,P.jsx)(`span`,{"aria-hidden":!0,className:`st-t-fast h-4 w-4 shrink-0 rounded-full transition-shadow ${t.id===n?`shadow-[inset_0_0_0_5px_var(--st-accent)]`:`shadow-[inset_0_0_0_1.5px_var(--st-t3)]`}`}),(0,P.jsxs)(`span`,{className:`min-w-0`,children:[(0,P.jsx)(`span`,{className:`block truncate`,children:t.note}),(0,P.jsx)(`span`,{className:`block truncate text-xs leading-[18px] text-[color:var(--st-t2)]`,children:t.url})]})]}),children:[(0,P.jsx)(y,{icon:yt,tip:e(`options.urlBackgroundEdit`),onClick:()=>v(t)}),(0,P.jsx)(y,{icon:Oe,tip:e(`options.urlBackgroundDelete`),onClick:()=>o?.(t.id)})]},t.id)),c?S(_):(0,P.jsx)(a,{label:t.length===0?(0,P.jsx)(T,{children:e(`options.urlBackgroundEmpty`)}):void 0,children:(0,P.jsx)(y,{icon:be,onClick:()=>{d(null),p(``),h(``),l(!0)},children:e(`options.urlBackgroundAdd`)})})]})},Dd=e({default:()=>Od}),Od=St({mode:`url`,order:40,labelKey:`options.visualizerBackgroundModeUrl`,labelFallback:`Embed`,glyph:(0,P.jsxs)(P.Fragment,{children:[(0,P.jsx)(`rect`,{x:`3.5`,y:`5`,width:`17`,height:`14`,rx:`2`}),(0,P.jsx)(`path`,{d:`M3.5 9.5h17`,opacity:`0.55`})]}),command:{title:`Background: Embedded Background`,description:`Switch background to embedded webpage mode`,keywords:[`embedded background`,`embed background`,`background embed`,`background url`,`url background`,`url`,`webpage`,`嵌入背景`,`网页背景`,`背景切换到 嵌入背景`,`背景切换到嵌入背景`]},render:({config:e})=>(0,P.jsx)(Cd,{urlBackgroundList:e?.url?.items,urlBackgroundSelectedId:e?.url?.selectedId}),renderSettingsPanel:({config:e,actions:t,...n})=>(0,P.jsx)(Ed,{...n,urlBackgroundList:e?.url?.items,urlBackgroundSelectedId:e?.url?.selectedId,onAddUrlBackgroundItem:t?.url?.onAdd,onUpdateUrlBackgroundItem:t?.url?.onUpdate,onDeleteUrlBackgroundItem:t?.url?.onDelete,onSetUrlBackgroundSelectedId:t?.url?.onSelect})}),{entries:kd,byMode:Ad}=(e=>{let t=Object.entries(e).map(([e,t])=>{if(!t.default)throw Error(`[VisualizerBackgroundRegistry] Missing default export in ${e}`);return t.default}),n={};return t.forEach(e=>{if(n[e.mode])throw Error(`[VisualizerBackgroundRegistry] Duplicate background mode "${e.mode}"`);n[e.mode]=e}),{entries:[...t].sort((e,t)=>e.order-t.order),byMode:n}})(Object.assign({"./common/entry.tsx":cn,"./latent/entry.tsx":Xr,"./monet/entry.tsx":Ga,"./nomand/entry.tsx":is,"./sora/entry.tsx":xd,"./url/entry.tsx":Dd}));pe(`VisualizerBackgroundRegistry`,kd.map(e=>e.mode),he);var jd=e=>Ad[e]??Ad.latent,Md=e=>e.config?.transparent?null:jd(e.config?.mode??`latent`).render(e),Nd=`video_layer_file_handle`,Pd=()=>typeof window<`u`&&typeof window.showOpenFilePicker==`function`,Fd=()=>new Promise(e=>{let t=document.createElement(`input`);t.type=`file`,t.accept=`video/*`,t.addEventListener(`change`,()=>e(t.files?.[0]??null),{once:!0}),t.addEventListener(`cancel`,()=>e(null),{once:!0}),t.click()}),Id=async()=>{let e=window.showOpenFilePicker;if(!e){let e=await Fd();return e?{file:e,handle:null}:null}try{let[t]=await e({multiple:!1,types:[{description:`Video`,accept:{"video/*":[`.mp4`,`.webm`,`.mov`,`.m4v`,`.mkv`,`.ogv`]}}]});return t?{file:await t.getFile(),handle:t}:null}catch(e){if(e instanceof DOMException&&e.name===`AbortError`)return null;throw e}},Ld=e=>se(Nd,e),Rd=()=>ce(Nd),zd=()=>oe(Nd),Bd=async(e,t)=>{let n=e,r=await n.queryPermission?.({mode:`read`})??`granted`;if(r!==`granted`&&t&&n.requestPermission&&(r=await n.requestPermission({mode:`read`})),r!==`granted`)return{status:`needs-permission`};try{return{status:`ready`,file:await e.getFile()}}catch{return{status:`missing`}}},Vd={min:.1,max:1},Hd=.6,Ud=`video_layer_enabled`,Wd=`video_layer_url`,Gd=`video_layer_opacity`,Kd=`video_layer_fit`,qd=e=>Number.isFinite(e)?Math.max(Vd.min,Math.min(Vd.max,e)):Hd,Jd=(e,t)=>{typeof window<`u`&&localStorage.setItem(e,t)},Yd=!1,Xd=ue((e,t)=>{let n=0,r=n=>{let r=t().localFileUrl;r&&URL.revokeObjectURL(r),e({localFileUrl:URL.createObjectURL(n),localFileName:n.name,localFileStatus:`ready`})},i=()=>{let n=t().localFileUrl;n&&URL.revokeObjectURL(n),e({localFileUrl:null,localFileName:null,localFileStatus:`none`})},a=async t=>{let a=n,o=await Rd();if(!o||a!==n)return;let s;try{s=await Bd(o,t)}catch(e){console.warn(`[VideoLayer] Failed to read the stored video handle:`,e);return}a===n&&(s.status===`ready`?r(s.file):s.status===`needs-permission`?e({localFileName:o.name,localFileStatus:`needs-permission`}):(await zd(),a===n&&i()))};return{videoLayerEnabled:je(Ud,!1),videoLayerUrl:Ae(Wd,``),videoLayerOpacity:qd(Number(Ae(Gd,String(Hd)))),videoLayerFit:Ae(Kd,`cover`)===`contain`?`contain`:`cover`,localFileUrl:null,localFileName:null,localFileStatus:`none`,canPersistLocalFile:Pd(),setVideoLayerEnabled:t=>{e({videoLayerEnabled:t}),ke(Ud,t)},setVideoLayerUrl:t=>{let n=t.trim();e({videoLayerUrl:n}),Jd(Wd,n)},setVideoLayerOpacity:t=>{let n=qd(t);e({videoLayerOpacity:n}),Jd(Gd,String(n))},setVideoLayerFit:t=>{e({videoLayerFit:t}),Jd(Kd,t)},pickLocalFile:async()=>{let e=await Id();return e?(n+=1,Yd=!0,e.handle?await Ld(e.handle):await zd(),r(e.file),t().setVideoLayerEnabled(!0),e.file.name):null},clearLocalFile:async()=>{n+=1,Yd=!0,i(),await zd()},restoreLocalFile:()=>a(!1),regrantLocalFile:()=>a(!0)}}),Zd=()=>{Yd||(Yd=!0,Xd.getState().restoreLocalFile())},Qd=2e3,$d=.35,ef=1,tf=({paused:e})=>{let t=(0,N.useRef)(null),n=(0,N.useRef)(e);n.current=e;let r=(0,N.useRef)(()=>{}),{enabled:i,url:a,opacity:o,fit:s,localFileUrl:c}=Xd(we(e=>({enabled:e.videoLayerEnabled,url:e.videoLayerUrl,opacity:e.videoLayerOpacity,fit:e.videoLayerFit,localFileUrl:e.localFileUrl}))),l=c??(a||null),u=i&&!!l;return(0,N.useEffect)(()=>{Zd()},[]),(0,N.useEffect)(()=>{let e=t.current;if(!u||!e)return;let i=()=>{if(n.current&&Je(Ke.getState())===fe.PLAYING||!Number.isFinite(e.duration)||e.duration<=0||e.seeking)return;let t=Ve.get()%e.duration;Math.abs(e.currentTime-t)>$d&&(e.currentTime=t)},a=()=>{Je(Ke.getState())===fe.PLAYING&&!n.current?e.play().catch(()=>{}):e.pause()},o=()=>{i(),a()};r.current=i,e.addEventListener(`loadedmetadata`,o),e.readyState>=HTMLMediaElement.HAVE_METADATA&&o();let s=Ke.subscribe((e,t)=>{Je(e)!==Je(t)&&a(),Ge(e)!==Ge(t)&&i()}),c=Ve.get(),l=Ve.on(`change`,e=>{Math.abs(e-c)>ef&&i(),c=e}),d=window.setInterval(i,Qd);return()=>{window.clearInterval(d),l(),s(),e.removeEventListener(`loadedmetadata`,o),e.pause()}},[u,l]),(0,N.useEffect)(()=>{let n=t.current;u&&n&&(e?n.pause():Je(Ke.getState())===fe.PLAYING&&(r.current(),n.play().catch(()=>{})))},[u,e]),!u||!l?null:(0,P.jsx)(`video`,{ref:t,src:l,muted:!0,loop:!0,playsInline:!0,preload:`auto`,"aria-hidden":!0,className:`absolute inset-0 h-full w-full pointer-events-none`,style:{opacity:o,objectFit:s}},l)},nf=(e,t)=>{let n=(e.enter.delay??0)+e.enter.duration;return{leave:{...e.leave,delay:0,duration:n,easing:`linear`},enter:{...e.enter,delay:0,duration:n,easing:`linear`},progress:t}},rf=(e,t,n)=>{let r=Math.min(1,Math.max(0,t.get()));if(r>=1)return e.playState===`paused`&&e.play(),null;let i=!0,a=()=>{i=!1,s()},o=t=>{if(!i)return;let o=Mt(t,r);if(o>=1){a(),e.finish();return}e.currentTime=o*n};e.pause();let s=t.on(`change`,o);return o(t.get()),()=>{i&&(a(),e.play())}},af=()=>{},of=e=>e.map(e=>({...e,waits:!1})),sf=(e,t,n,r)=>{let i=e[e.length-1],a=i.leaving&&e.length>1?e.slice(0,-1):e,o=a[a.length-1];if(o.value===t)return n?o.waits&&!r?of(e):e:e.length===1&&!o.waits?e:[{...o,waits:!1}];let s={key:i.key+1,value:t,leaving:!1,comesIn:n,waits:n&&r};if(!n)return[s];let c=a.length>1?a[a.length-2]:null;return o.waits?c?c.value===t?[{...c,leaving:!1,waits:!1}]:[{...c,waits:s.waits},s]:[s]:c?.value===t?[{...c,leaving:!1,waits:!1},{...o,leaving:!0,waits:!1}]:[{...o,leaving:!0,waits:s.waits},s]},cf=(e,t)=>{let n=e[e.length-1];return n.key===t&&n.waits?of(e):e},lf=1e3,uf=(e,t,n)=>{let[r,i]=(0,N.useState)(()=>[{key:0,value:e,leaving:!1,comesIn:!1,waits:!1}]),a=sf(r,e,t,n);return a!==r&&i(a),[a,(0,N.useCallback)(e=>{i(t=>t.filter(t=>t.key!==e))},[]),(0,N.useCallback)(e=>{i(t=>cf(t,e))},[])]},df=(e,t,n,r,i)=>{let a=(0,N.useRef)(null),o=(0,N.useRef)(null),[s]=(0,N.useState)(()=>t.comesIn&&n?{...n.enter,progress:n.progress}:null),{key:c,leaving:l,waits:u}=t;(0,N.useLayoutEffect)(()=>{let t=e.current;if(!s||!t||typeof t.animate!=`function`)return;let{from:n,delay:r,duration:c,easing:l}=s,u=t.animate([{...n,offset:0}],{delay:r,duration:c,easing:l,fill:`backwards`});a.current=u;let d=i?.();return d&&u.finished.then(d,d),()=>{o.current?.(),u.cancel(),d?.()}},[e,s,i]);let d=u&&!l,f=!!s?.progress&&n?.progress===s?.progress;(0,N.useLayoutEffect)(()=>{let e=a.current;e&&(d?e.pause():f&&s?.progress?o.current??=rf(e,s.progress,(s.delay??0)+s.duration)??af:(o.current?.(),o.current=af,e.playState===`paused`&&e.play()))},[s,d,f]),(0,N.useLayoutEffect)(()=>{if(!l)return;let t=e.current;if(!n||!t||typeof t.animate!=`function`){r(c);return}if(u)return;let s=a.current;if(s?.playState===`running`||s?.playState===`paused`){try{s.commitStyles()}catch{}o.current?.(),s.cancel()}let{to:d,...f}=n.leave,p=t.animate([{...d,offset:1}],{...f,fill:`forwards`});p.onfinish=()=>r(c);let m=(f.delay??0)+f.duration,h=n.progress?rf(p,n.progress,m):null,g=h?void 0:window.setTimeout(()=>r(c),m+lf),_=i?.();return()=>{window.clearTimeout(g),h?.(),p.cancel(),_?.()}},[e,l,u,n,r,c,i])},ff=1e3,pf=(e,t)=>t&&!e?.transparent?e?.mode??`latent`:null,mf=(e,t)=>pf(e,!0)===t?e:{...e,mode:t,transparent:!1},hf=(e,t,n)=>{let r=pf(e.config,t);if(r===null)return null;let i=n?jd(r).song?.({...e,config:mf(e.config,r)})??[]:[];return JSON.stringify([r,...i])},gf=e=>JSON.parse(e)[0],_f=e=>({...e,leave:{to:{opacity:1,filter:`none`,transform:`none`},duration:(e.enter.delay??0)+e.enter.duration,easing:`linear`}}),vf=({background:e,inputs:t,now:n,transition:r,styleWaits:i,onLeft:a,onStart:o,render:s})=>{let c=(0,N.useRef)(null);df(c,e,r,a);let{key:l,value:u,leaving:d}=e,f=d||i||u!==n,p=(0,N.useRef)(t),m=p.current,h=f?{...t,config:m.config,coverUrl:m.coverUrl,seed:m.seed,theme:m.theme}:t;(0,N.useLayoutEffect)(()=>{p.current=h});let g=e.waits&&!d,_=(0,N.useRef)(!1),v=(0,N.useRef)(i),y=(0,N.useRef)(!1),b=(0,N.useRef)(!1),x=(0,N.useCallback)(()=>{_.current&&y.current&&!v.current&&o(l)},[o,l]),S=(0,N.useMemo)(()=>({claim:()=>{b.current=!0},drawn:()=>{y.current=!0,x()}}),[x]);if((0,N.useLayoutEffect)(()=>{b.current||(y.current=!0)},[]),(0,N.useLayoutEffect)(()=>(_.current=g,v.current=i,x(),()=>{_.current=!1}),[g,i,x]),(0,N.useEffect)(()=>{if(!g)return;let e=window.setTimeout(()=>S.drawn(),ff);return()=>window.clearTimeout(e)},[g,S]),u===null)return null;let C=gf(u);return(0,P.jsx)(`div`,{ref:c,className:`absolute inset-0`,inert:d,"data-visualizer-background":C,children:(0,P.jsx)(Dt.Provider,{value:S,children:(0,P.jsx)(kt.Provider,{value:e.waits&&!d,children:s({...h,config:mf(h.config,C)})})})})},yf=({inputs:e,drawn:t,transition:n,waits:r,render:i})=>{let a=n!==null,o=hf(e,t,a),[s,c,l]=uf((0,N.useDeferredValue)(o),a,a),u=(0,N.useMemo)(()=>n?_f(n):null,[n]),d=s.findIndex(e=>!e.leaving),f=d>=0&&s[d].value!==null;return(0,P.jsx)(P.Fragment,{children:s.map((t,a)=>(0,P.jsx)(vf,{background:t,inputs:e,now:o,transition:t.leaving&&f&&a<d?u:n,styleWaits:r,onLeft:c,onStart:l,render:i},t.key))})},bf=!1,xf=new Set,Sf=e=>(xf.add(e),()=>{xf.delete(e)}),Cf=()=>bf,wf=()=>(0,N.useSyncExternalStore)(Sf,Cf,()=>!1),Tf=(0,N.createContext)(null),Ef=({theme:e,audioPower:t,audioBands:n,sharedProps:r,renderBackground:i,transition:a=null,waits:o=!1})=>{let s=r?.staticMode??!1,c=r?.paused??!1;return(0,P.jsxs)(P.Fragment,{children:[(0,P.jsx)(yf,{inputs:{config:r?.background,theme:e,isDaylight:r?.isDaylight??!1,coverUrl:Wa(r?.coverUrl,1024)||void 0,audioPower:t,audioBands:n,seed:r?.seed,staticMode:s||(r?.backgroundStaticMode??!1),paused:c,blendMs:a?(a.enter.delay??0)+a.enter.duration:0,blendProgress:a?.progress},drawn:i,transition:a,waits:o,render:e=>(0,P.jsx)(Md,{...e})}),!r?.isPreviewMode&&!s&&le&&(0,P.jsx)(tf,{paused:c})]})},Df=({entry:e,props:t,transition:n,waits:r,children:i})=>{let[a,o]=(0,N.useState)(null),s=(0,N.useMemo)(()=>({pointerArea:a}),[a]),c=!t.isPreviewMode&&!t.staticMode,l={theme:t.theme,isDaylight:t.isDaylight??!1,paused:t.paused??!1},u=wf()&&!t.isPreviewMode&&!t.staticMode;return(0,P.jsxs)(`div`,{ref:o,className:`relative w-full h-full overflow-hidden`,style:{opacity:t.visualizerOpacity??1},children:[(0,P.jsx)(Ef,{theme:t.theme,audioPower:t.audioPower,audioBands:t.audioBands,sharedProps:e.background?{...t,background:e.background(t)}:t,renderBackground:e.background!==!1&&!u,transition:n,waits:r}),c&&(0,P.jsx)(qe,{slot:`player.stage.back`,...l}),(0,P.jsx)(Tf.Provider,{value:s,children:i}),c&&(0,P.jsx)(qe,{slot:`player.stage.front`,...l,className:`absolute inset-0 pointer-events-none z-20`})]})};export{at as _,nf as a,Xd as c,Zt as d,Mt as f,lt as g,Et as h,wf as i,Tr as l,Ot as m,Tf as n,df as o,Dt as p,Ef as r,uf as s,Df as t,Er as u,nt as v};