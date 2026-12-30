import WidgetKit
import SwiftUI
import AppIntents
#if canImport(ActivityKit)
import ActivityKit
#endif


// Other-certificate fix: discover App Group from the embedded
// provisioning profile (host app bundle; appex reads the same
// host profile). Prefer hardcoded owner group when entitled,
// else first entitled group.*, else fallback. (SecTask APIs are
// macOS-only in the SDK.)
// SideStore/AltStore test: ALTAppGroups in this bundle's Info.plist
// (SideStore writes it into host app and appex) is the actual
// provisioned group (declared id + ".TEAMID") and wins over the
// provisioning profile, which wins over the hardcoded fallback.
func resolvedGroupID(_ fallback:String)->(String,String){
 if let alt=Bundle.main.infoDictionary?["ALTAppGroups"]{
  let altGroups:[String]=(alt as? [String]) ?? ((alt as? String).map{[$0]} ?? [])
  if let g=altGroups.first(where:{$0.hasPrefix("group.")}){ return (g,"alt") }
 }
 let bundle=Bundle.main.bundleURL
 let candidates=[bundle.appendingPathComponent("embedded.mobileprovision"),
                 bundle.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("embedded.mobileprovision")]
 for url in candidates{
  guard let raw=try? Data(contentsOf:url),
        let start=raw.range(of:Data("<?xml".utf8)),
        let end=raw.range(of:Data("</plist>".utf8),options:.backwards) else{ continue }
  let plist=raw.subdata(in:start.lowerBound..<end.upperBound)
  guard let root=try? PropertyListSerialization.propertyList(from:plist,options:[],format:nil) as? [String:Any],
        let ent=root["Entitlements"] as? [String:Any],
        let groups=ent["com.apple.security.application-groups"] as? [String],!groups.isEmpty else{ continue }
  if groups.contains(fallback){ return (fallback,"profile") }
  if let g=groups.first(where:{$0.hasPrefix("group.")}){ return (g,"profile") }
  return (fallback,"fallback")
 }
 return (fallback,"fallback")
}
let resolvedGroup=resolvedGroupID("group.wow.caicai.coda")
let groupID=resolvedGroup.0
let groupSource=resolvedGroup.1
var lastProviderLog=""
func wlog(_ msg:String){ guard UserDefaults(suiteName:groupID)?.bool(forKey:"widgetLogEnabled")==true else{return}; if let dir=FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:groupID){ let line="\(Date().timeIntervalSince1970) widget \(msg)\n"; let u=dir.appendingPathComponent("bridge-log.txt"); if let h=try? FileHandle(forWritingTo:u){ h.seekToEndOfFile(); h.write(line.data(using:.utf8)!); try? h.close() } else { try? line.write(to:u,atomically:true,encoding:.utf8) } } }

// Continuous rotation: WidgetKit._ClockHandRotationEffect (public in
// iOS 14-15.6 SDK, removed from interface at 16.1, symbol still exported;
// render server rotates continuously, no timeline frames). Runtime bridge
// adapted from giljihun/ClockHandKit (MIT): _typeByName + Codable payload.
// honorIdealizedDate required by iOS 27 decoder, ignored earlier.
struct ClockHandData:Encodable{
 let period:Double;let timeZone:TimeZone;let anchor:UnitPoint
 enum CodingKeys:String,CodingKey{case period,timeZone,anchor,honorIdealizedDate}
 func encode(to encoder:Encoder)throws{
  var c=encoder.container(keyedBy:CodingKeys.self)
  try c.encode(period,forKey:.period)
  try c.encode(timeZone,forKey:.timeZone)
  try c.encode(false,forKey:.honorIdealizedDate)
  var a=c.nestedUnkeyedContainer(forKey:.anchor)
  try a.encode(Double(anchor.x));try a.encode(Double(anchor.y))
 }
}
func applyClockHand<V:View>(_ view:V,period:Double)->AnyView{
 guard let t=_typeByName("9WidgetKit24_ClockHandRotationEffectV"),
       let dt=t as? any Decodable.Type,
       let json=try? JSONEncoder().encode(ClockHandData(period:period,timeZone:.current,anchor:.center)),
       let decoded=try? JSONDecoder().decode(dt,from:json),
       let modifier=decoded as? any ViewModifier
 else{ wlog("clockhand bridge FAIL period=\(period)"); return AnyView(view) }
 return AnyView(applyMod(view,modifier:modifier))
}
func applyMod<V:View,M:ViewModifier>(_ view:V,modifier:M)->some View{view.modifier(modifier)}
extension View{
 func clockHandSpin(period:Double)->some View{applyClockHand(self,period:period)}
}
// v2.2 test rename only: stored 0=关闭, 2=常规(默认,原慢速), 1=稍快(原常规); periods unchanged.
struct SpinMod:ViewModifier{let period:Double;@ViewBuilder func body(content:Content)->some View{if period>0{content.clockHandSpin(period:period)}else{content}}}
// v2.5 test: animatable clip for large rectangular cover morph, so
// pause<->play shrinks uniformly while cropping closes/opens.
struct MorphClipShape:Shape{
 var insetX:CGFloat;var insetY:CGFloat;var radius:CGFloat
 var animatableData:AnimatablePair<CGFloat,AnimatablePair<CGFloat,CGFloat>>{
  get{AnimatablePair(insetX,AnimatablePair(insetY,radius))}
  set{insetX=newValue.first;insetY=newValue.second.first;radius=newValue.second.second}
 }
 func path(in rect:CGRect)->Path{RoundedRectangle(cornerRadius:radius,style:.continuous).path(in:rect.insetBy(dx:insetX,dy:insetY))}
}
@available(iOS 17.0, *)
struct TogglePlayIntent:AudioPlaybackIntent{
 static var title:LocalizedStringResource="播放/暂停"
 static var isDiscoverable=false
 // bridge25: state-separated tap. This intent is only bound while
 // PLAYING (app alive with audio session, bridge polling), so pause
 // is instant. bridge24 device log proved BOTH conditional-open
 // routes dead in widget intent context: continueInForeground
 // foreground-FAIL LNActionExecutorErrorDomain Code=2018 (canContinue
 // =true, system refused, 6 attempts) and URL scheme appFound=false.
 // Paused tap therefore uses PlayOpenIntent below (openAppWhenRun,
 // the system-sanctioned host-app open) instead of retrying those.
 func perform()async throws->some IntentResult{
  let t0=Date().timeIntervalSince1970
  func el()->String{String(format:"%.3f",Date().timeIntervalSince1970-t0)}
  let dir=FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:groupID)
  var hbAge = -1.0; var hbState="none"
  if let dir=dir,let t=try? String(contentsOf:dir.appendingPathComponent("heartbeat.txt"),encoding:.utf8){
   let parts=t.split(separator:" "); if parts.count>=2{ hbAge=t0-(Double(parts[0]) ?? t0); hbState=String(parts[1]) }
  }
  let d=UserDefaults(suiteName:groupID)
  let cur=d?.bool(forKey:"playing") ?? false
  let desired = !cur
  let stamp=t0
  wlog("intent begin cur=\(cur) desired=\(desired) stamp=\(stamp) heartbeatAge=\(String(format:"%.2f",hbAge)) heartbeatState=\(hbState) title=\(d?.string(forKey:"title") ?? "")")
  // bridge26 hybrid: paused + stale heartbeat = app suspended, a
  // command would无人执行 and intent cannot open the app (dead
  // routes bridge24/25). Switch widget to Link form; next tap opens
  // Coda and auto-plays via URL callback. Fresh heartbeat falls
  // through to direct toggle play, no app open.
  if desired && hbAge>3{
   if let dir=dir{ try? "\(stamp) 0".write(to:dir.appendingPathComponent("tap-state.txt"),atomically:true,encoding:.utf8) }
   d?.set(true,forKey:"tapLink"); d?.synchronize()
   WidgetCenter.shared.reloadTimelines(ofKind:"CodaPlayerWidget")
   wlog("intent direct-play stale-heartbeat heartbeatAge=\(String(format:"%.2f",hbAge)) switch-to-link stamp=\(stamp) elapsed=\(el())")
   return .result()
  }
  if desired{ wlog("intent direct-play fresh-heartbeat heartbeatAge=\(String(format:"%.2f",hbAge)) stamp=\(stamp)") }
  // tap-delay test: provider process can read stale/torn shared
  // defaults for ~1s after a tap (device log: intent wrote
  // playing=false, provider 8ms later still loaded playing=true,
  // paused timeline only ~1.1s after tap). tap-state.txt is a
  // direct file read with no defaults cache; provider trusts a
  // fresh tap state over shared defaults. Bridge force-write /
  // verify-revert stamps are newer and take over again.
  if let dir=dir{ try? "\(stamp) \(desired ? 1 : 0)".write(to:dir.appendingPathComponent("tap-state.txt"),atomically:true,encoding:.utf8) }
  d?.set(desired,forKey:"playing"); d?.set(desired,forKey:"desiredPlaying")
  d?.set(stamp,forKey:"commandStamp"); d?.set(stamp,forKey:"stamp")
  d?.synchronize()
  if let dir=dir{
   try? "\(stamp) \(desired ? 1 : 0)".write(to:dir.appendingPathComponent("command.txt"),atomically:true,encoding:.utf8)
  }
  wlog("intent cmd-written stamp=\(stamp) elapsed=\(el())")
  CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),CFNotificationName("coda.widget.toggle" as CFString),nil,nil,true)
  WidgetCenter.shared.reloadTimelines(ofKind:"CodaPlayerWidget")
  wlog("intent reload-sent stamp=\(stamp) elapsed=\(el())")
  // bridge23: optimistic form change first. bridge22 waited up to
  // 3.2s for result.txt inside perform(), and the widget form only
  // changed after perform() returned (device: tap got slow). Now
  // wait only a short ack window (0.7s): ack means bridge alive and
  // toggling; return at once so animation plays immediately. Final
  // verify runs async in the bridge; on MISMATCH it reverts the
  // form and tries opening Coda, logging every step. No ack in
  // 0.7s = app killed/unresponsive: try opening Coda here.
  let ackURL=dir?.appendingPathComponent("ack.txt")
  var acked=false
  for _ in 0..<14{
   if let u=ackURL,let t=try? String(contentsOf:u,encoding:.utf8),abs((Double(t) ?? 0)-stamp)<0.001{ acked=true; break }
   try? await Task.sleep(nanoseconds:50_000_000)
  }
  wlog("intent ack-wait acked=\(acked) stamp=\(stamp) elapsed=\(el())")
  if acked{
   d?.set(false,forKey:"tapLink"); d?.synchronize()
   wlog("intent return-fast stamp=\(stamp) elapsed=\(el())")
   return .result()
  }
  // No ack while playing form shown: app died under a stale playing
  // entry. Revert form to real (paused) state; next tap is then the
  // paused-state PlayOpenIntent, which opens Coda. No conditional
  // foreground attempt here: bridge24 log proved it refused.
  if let dir=dir{ try? "\(Date().timeIntervalSince1970) 0".write(to:dir.appendingPathComponent("tap-state.txt"),atomically:true,encoding:.utf8) }
  d?.set(false,forKey:"playing"); d?.set(false,forKey:"desiredPlaying")
  d?.set(true,forKey:"tapLink") // v2.1: no ack = host dead, next tap opens Coda
  d?.synchronize()
  WidgetCenter.shared.reloadTimelines(ofKind:"CodaPlayerWidget")
  wlog("intent form-reverted playing=false reason=no-ack desired=\(desired) switch-to-link=true stamp=\(stamp) elapsed=\(el())")
  wlog("intent return-noack stamp=\(stamp) elapsed=\(el())")
  return .result()
 }
}


// v2.3 test: ＜ ＞ beside the time row skip prev/next. Command file
// carries "stamp prev|next"; bridge calls PlayerService.previous()/next().
// Buttons sit ABOVE the full-area play/pause button in the ZStack, so
// their 26pt frames win the tap and the rest still toggles play/pause.
func performSkip(next:Bool)async{
 // Optimistic skip (owner direction): show the predicted track at
 // once -- next* for ＞, prev* for ＜, both pre-written by the
 // bridge queue refresh and trusted only for the song now shown
 // (ForTitle/ForDuration match, same guard as loadNext). Manual
 // next under repeat-one is NOT next* (that is the natural-end
 // repeat of the current song), so it is never shown optimistically.
 // No ack wait: the form only changes after perform() returns, so
 // waiting was the visible lag. The bridge writes the real state
 // when the host switches, and reverts if the skip never lands.
 let stamp=Date().timeIntervalSince1970
 let dir=FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:groupID)
 let d=UserDefaults(suiteName:groupID)
 let prefix=next ? "next" : "prev"
 let curTitle=d?.string(forKey:"title") ?? ""
 let curDur=d?.double(forKey:"duration") ?? 0
 let pTitle=d?.string(forKey:prefix+"Title") ?? ""
 let forTitle=d?.string(forKey:prefix+"ForTitle") ?? ""
 let forDur=d?.double(forKey:prefix+"ForDuration") ?? 0
 let repeatMode=d?.integer(forKey:"repeatMode") ?? 0
 let trusted = !pTitle.isEmpty && (forTitle.isEmpty || forTitle==curTitle) && !(forDur>0 && curDur>0 && abs(forDur-curDur)>2) && !(next && repeatMode==2)
 wlog("intent skip begin dir=\(next ? "next" : "prev") stamp=\(stamp) optimistic=\(trusted) cur=\(curTitle) pred=\(pTitle) for=\(forTitle) repeat=\(repeatMode)")
 if trusted{
  if let dir=dir{ try? "\(stamp) 1".write(to:dir.appendingPathComponent("tap-state.txt"),atomically:true,encoding:.utf8)
   // bridge reads this file, not shared defaults (cross-process
   // defaults cache can still show the old title there)
   try? "\(stamp)\n\(pTitle)".write(to:dir.appendingPathComponent("skip-state.txt"),atomically:true,encoding:.utf8) }
  d?.set(pTitle,forKey:"title")
  d?.set(d?.string(forKey:prefix+"Artist") ?? "",forKey:"artist")
  d?.set(d?.string(forKey:prefix+"Album") ?? "",forKey:"album")
  d?.set(d?.double(forKey:prefix+"Duration") ?? 0,forKey:"duration")
  if let cov=d?.string(forKey:prefix+"CoverName"),!cov.isEmpty{ d?.set(cov,forKey:"coverName") }
  d?.set(0.0,forKey:"elapsed"); d?.set(stamp,forKey:"stamp"); d?.set(stamp,forKey:"commandStamp")
  d?.set(true,forKey:"playing"); d?.set(true,forKey:"desiredPlaying"); d?.set(false,forKey:"tapLink")
  d?.set("",forKey:"lyricLine")
  d?.synchronize()
 }
 if let dir=dir{ try? "\(stamp) \(next ? "next" : "prev")".write(to:dir.appendingPathComponent("command.txt"),atomically:true,encoding:.utf8) }
 CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),CFNotificationName("coda.widget.toggle" as CFString),nil,nil,true)
 WidgetCenter.shared.reloadTimelines(ofKind:"CodaPlayerWidget")
 wlog("intent skip reload-sent optimistic=\(trusted) dir=\(next ? "next" : "prev") stamp=\(stamp)")
}
@available(iOS 17.0, *)
struct PrevTrackIntent:AudioPlaybackIntent{
 static var title:LocalizedStringResource="上一曲"
 static var isDiscoverable=false
 func perform()async throws->some IntentResult{ await performSkip(next:false); return .result() }
}
@available(iOS 17.0, *)
struct NextTrackIntent:AudioPlaybackIntent{
 static var title:LocalizedStringResource="下一曲"
 static var isDiscoverable=false
 func perform()async throws->some IntentResult{ await performSkip(next:true); return .result() }
}

// Unified 5-mode catalog mirrored inside Widget extension (no host target import needed).
let codaWidgetModes:[(raw:String,short:String,symbol:String)]=[
 ("sequential","顺序","arrow.right.to.line"),
 ("listLoop","循环","repeat"),
 ("singleLoop","单曲","repeat.1"),
 ("shuffle","随机","shuffle"),
 ("roaming","漫游","dot.radiowaves.left.and.right")
]
func nextWidgetMode(from raw:String)->(raw:String,short:String,symbol:String){
 guard let idx=codaWidgetModes.firstIndex(where:{$0.raw==raw}) else{ return codaWidgetModes[1] }
 return codaWidgetModes[(idx+1)%codaWidgetModes.count]
}
@available(iOS 17.0, *)
struct CyclePlaylistIntent:AudioPlaybackIntent{
 static var title:LocalizedStringResource="切换歌单"
 static var isDiscoverable=false
 func perform()async throws->some IntentResult{
  let stamp=Date().timeIntervalSince1970
  let dir=FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:groupID)
  let d=UserDefaults(suiteName:groupID)
  d?.set(stamp,forKey:"commandStamp")
  d?.synchronize()
  if let dir=dir{ try? "\(stamp) cycle-playlist".write(to:dir.appendingPathComponent("command.txt"),atomically:true,encoding:.utf8) }
  CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),CFNotificationName("coda.widget.toggle" as CFString),nil,nil,true)
  WidgetCenter.shared.reloadTimelines(ofKind:"CodaPlayerWidget")
  wlog("intent cycle-playlist stamp=\(stamp)")
  return .result()
 }
}
@available(iOS 17.0, *)
struct CyclePlaybackModeIntent:AudioPlaybackIntent{
 static var title:LocalizedStringResource="切换播放模式"
 static var isDiscoverable=false
 func perform()async throws->some IntentResult{
  let stamp=Date().timeIntervalSince1970
  let dir=FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:groupID)
  let d=UserDefaults(suiteName:groupID)
  let next=nextWidgetMode(from:d?.string(forKey:"playbackMode") ?? "listLoop")
  d?.set(next.raw,forKey:"playbackMode")
  d?.set(next.short,forKey:"playbackModeTitle")
  d?.set(next.symbol,forKey:"playbackModeSymbol")
  d?.set(stamp,forKey:"commandStamp")
  d?.synchronize()
  if let dir=dir{ try? "\(stamp) cycle-mode".write(to:dir.appendingPathComponent("command.txt"),atomically:true,encoding:.utf8) }
  CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),CFNotificationName("coda.widget.toggle" as CFString),nil,nil,true)
  WidgetCenter.shared.reloadTimelines(ofKind:"CodaPlayerWidget")
  wlog("intent cycle-mode next=\(next.raw) stamp=\(stamp)")
  return .result()
 }
}
@available(iOS 17.0, *)
struct ToggleLikeIntent:AudioPlaybackIntent{
 static var title:LocalizedStringResource="收藏当前歌曲"
 static var isDiscoverable=false
 func perform()async throws->some IntentResult{
  let stamp=Date().timeIntervalSince1970
  let dir=FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:groupID)
  let d=UserDefaults(suiteName:groupID)
  let nextLiked = !(d?.bool(forKey:"liked") ?? false)
  d?.set(nextLiked,forKey:"liked")
  d?.set(stamp,forKey:"commandStamp")
  d?.synchronize()
  if let dir=dir{ try? "\(stamp) toggle-like".write(to:dir.appendingPathComponent("command.txt"),atomically:true,encoding:.utf8) }
  CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),CFNotificationName("coda.widget.toggle" as CFString),nil,nil,true)
  WidgetCenter.shared.reloadTimelines(ofKind:"CodaPlayerWidget")
  wlog("intent toggle-like liked=\(nextLiked) stamp=\(stamp)")
  return .result()
 }
}

// iOS 16/17 compatibility helpers: AppIntents AudioPlaybackIntent requires iOS 17+,
// so iOS 16 falls back to opening Coda via coda-widget:// URLs handled by CodaIOSApp.
extension View{
 @ViewBuilder func codaSymbolReplaceTransition()->some View{
  if #available(iOS 17.0,*){ self.contentTransition(.symbolEffect(.replace)) }
  else{ self }
 }
}
extension WidgetConfiguration{
 func codaContentMarginsDisabled()->some WidgetConfiguration{
  // WidgetKit exposes contentMarginsDisabled() as @_alwaysEmitIntoClient from iOS 15.0+,
  // guarding _contentMarginsDisabled() behind #available(iOS 17.0, *) internally.
  self.contentMarginsDisabled()
 }
}
@ViewBuilder func widgetTogglePlayControl<Label:View>(playing:Bool,tapLink:Bool=false,@ViewBuilder label:()->Label)->some View{
 if #available(iOS 17.0,*){
  if playing || !tapLink{
   Button(intent:TogglePlayIntent()){ label() }.buttonStyle(.plain)
  }else{
   Link(destination:URL(string:"coda-widget://open?play=1")!){ label() }
  }
 }else{
  Link(destination:URL(string:playing ? "coda-widget://open?action=toggle" : "coda-widget://open?play=1")!){ label() }
 }
}
@ViewBuilder func widgetPrevTrackControl<Label:View>(@ViewBuilder label:()->Label)->some View{
 if #available(iOS 17.0,*){
  Button(intent:PrevTrackIntent()){ label() }.buttonStyle(.plain)
 }else{
  Link(destination:URL(string:"coda-widget://open?action=prev")!){ label() }
 }
}
@ViewBuilder func widgetNextTrackControl<Label:View>(@ViewBuilder label:()->Label)->some View{
 if #available(iOS 17.0,*){
  Button(intent:NextTrackIntent()){ label() }.buttonStyle(.plain)
 }else{
  Link(destination:URL(string:"coda-widget://open?action=next")!){ label() }
 }
}
@ViewBuilder func widgetCyclePlaylistControl<Label:View>(@ViewBuilder label:()->Label)->some View{
 if #available(iOS 17.0,*){
  Button(intent:CyclePlaylistIntent()){ label() }.buttonStyle(.plain)
 }else{
  Link(destination:URL(string:"coda-widget://open?action=playlists")!){ label() }
 }
}
@ViewBuilder func widgetCycleModeControl<Label:View>(@ViewBuilder label:()->Label)->some View{
 if #available(iOS 17.0,*){
  Button(intent:CyclePlaybackModeIntent()){ label() }.buttonStyle(.plain)
 }else{
  Link(destination:URL(string:"coda-widget://open?action=modes")!){ label() }
 }
}
@ViewBuilder func widgetToggleLikeControl<Label:View>(@ViewBuilder label:()->Label)->some View{
 if #available(iOS 17.0,*){
  Button(intent:ToggleLikeIntent()){ label() }.buttonStyle(.plain)
 }else{
  Link(destination:URL(string:"coda-widget://open?action=like")!){ label() }
 }
}

// bridge26: paused-state tap is a system Link to coda-widget://open?play=1.
// bridge25 device log: openAppWhenRun intent produced NO intent log at
// all on paused tap (system never ran it), joining continueInForeground
// (Code=2018) and extension URL open (appFound=false) as dead routes.
// A widget Link is handled by the system itself: it foregrounds the
// app that registered the scheme, no extension code runs. The bridge
// hooks the host's openURL callbacks, sees play=1, writes the
// desired=play command and toggles; manual app open has no URL, so
// no误播. Scheme stays coda-widget (already registered in host
// Info.plist); if original-ID and changed-ID copies coexist, the
// system may open either registrant -- known tradeoff, logged.
struct Entry:TimelineEntry{let date:Date;var relevance:TimelineEntryRelevance?{TimelineEntryRelevance(score:100)};let title:String;let artist:String;let album:String;let elapsed:Double;let duration:Double;let playing:Bool;let cover:UIImage?;var tapLink:Bool=false;var bgMode:Int=3;var spinMode:Int=2;var lyric:String="";var showLyrics:Bool=false;var lyricOffset:Double=0;var tapLyricSkip:Bool=false;var mediumSpinMode:Int=0;var squareCover:Bool=true;var largeSpinMode:Int=2;var playbackModeRaw:String="listLoop";var playbackModeTitle:String="循环";var playbackModeSymbol:String="repeat";var liked:Bool=false;var activePlaylistTitle:String="";var blendR:Double=0.85;var blendG:Double=0.55;var blendB:Double=0.55
 // v2.2 test: lyrics on + playing + a lyric line present -> title
 // line is the lock-screen lyric, subtitle becomes 歌名 · 歌手
 // (same pairing the lock screen shows). Otherwise true song name
 // and 歌手 · 专辑, exactly as formal. Identity never uses lyric.
 var lyricActive:Bool{showLyrics && playing && !lyric.isEmpty}
 var displayTitle:String{lyricActive ? lyric : title}
 var subtitle:String{lyricActive ? (artist.isEmpty ? title : "\(title) · \(artist)") : (album.isEmpty ? artist : (artist.isEmpty ? album : "\(artist) · \(album)"))}
 func derived(date:Date,elapsed:Double?=nil,playing:Bool?=nil,tapLink:Bool?=nil,lyric:String?=nil,lyricOffset:Double?=nil)->Entry{
  Entry(date:date,title:title,artist:artist,album:album,elapsed:elapsed ?? self.elapsed,duration:duration,playing:playing ?? self.playing,cover:cover,tapLink:tapLink ?? self.tapLink,bgMode:bgMode,spinMode:spinMode,lyric:lyric ?? self.lyric,showLyrics:showLyrics,lyricOffset:lyricOffset ?? self.lyricOffset,tapLyricSkip:tapLyricSkip,mediumSpinMode:mediumSpinMode,squareCover:squareCover,largeSpinMode:largeSpinMode,playbackModeRaw:playbackModeRaw,playbackModeTitle:playbackModeTitle,playbackModeSymbol:playbackModeSymbol,liked:liked,activePlaylistTitle:activePlaylistTitle,blendR:blendR,blendG:blendG,blendB:blendB)
 }
}
struct Provider:TimelineProvider{
 func loadCover(_ name:String?)->UIImage?{
  guard let name=name,!name.isEmpty,
        let url=FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:groupID)?.appendingPathComponent(name),
        let data=try? Data(contentsOf:url),let raw=UIImage(data:data) else{ return nil }
  let maxPx:CGFloat=240; let px=max(raw.size.width,raw.size.height)*raw.scale
  if px<=maxPx{ return raw }
  let sc=maxPx/px; let sz=CGSize(width:raw.size.width*sc,height:raw.size.height*sc)
  return UIGraphicsImageRenderer(size:sz).image{_ in raw.draw(in:CGRect(origin:.zero,size:sz))}
 }
 // bridge18: predicted next track written by the bridge (next* keys).
 // Only trusted when it was predicted for the song now playing
 // (nextForTitle/nextForDuration match), so a stale prediction from a
 // previous song/session can never pre-schedule the wrong frame.
 func loadNext(_ date:Date,current:Entry)->Entry?{
  let d=UserDefaults(suiteName:groupID)
  guard let title=d?.string(forKey:"nextTitle"),!title.isEmpty else{ return nil }
  let forTitle=d?.string(forKey:"nextForTitle") ?? ""
  let forDur=d?.double(forKey:"nextForDuration") ?? 0
  if !forTitle.isEmpty && forTitle != current.title{ return nil }
  if forDur>0 && current.duration>0 && abs(forDur-current.duration)>2{ return nil }
  let nextCover = loadCover(d?.string(forKey:"nextCoverName"))
  let nextRGB = blendDominant(nextCover)
  return Entry(date:date,title:title,artist:d?.string(forKey:"nextArtist") ?? "",
               album:d?.string(forKey:"nextAlbum") ?? "",elapsed:0,
               duration:d?.double(forKey:"nextDuration") ?? 0,playing:true,
               cover:nextCover,tapLink:false,bgMode:current.bgMode,spinMode:current.spinMode,lyric:"",showLyrics:current.showLyrics,mediumSpinMode:current.mediumSpinMode,squareCover:current.squareCover,largeSpinMode:current.largeSpinMode,playbackModeRaw:current.playbackModeRaw,playbackModeTitle:current.playbackModeTitle,playbackModeSymbol:current.playbackModeSymbol,liked:false,activePlaylistTitle:current.activePlaylistTitle,blendR:nextRGB.0,blendG:nextRGB.1,blendB:nextRGB.2)
 }
 func load(_ date:Date)->Entry{
  let d=UserDefaults(suiteName:groupID)
  let sharedPlaying=d?.bool(forKey:"playing") ?? false
  let base=d?.double(forKey:"elapsed") ?? 0; let dur=d?.double(forKey:"duration") ?? 0
  let stamp=d?.double(forKey:"stamp") ?? date.timeIntervalSince1970
  // v2.1 kill fix: bridge heartbeat is written every 1s while the host
  // process lives (incl. background audio). Shared playing=true with a
  // heartbeat older than 15s means the host was killed/suspended under
  // a stale playing state: render paused (full-screen cover, Link tap
  // opens Coda) and freeze elapsed at the last heartbeat moment.
  var hbStamp=0.0
  if let dir=FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:groupID),
     let t=try? String(contentsOf:dir.appendingPathComponent("heartbeat.txt"),encoding:.utf8),
     let first=t.split(separator:" ").first,let hb=Double(first){ hbStamp=hb }
  let hbAge0=hbStamp>0 ? date.timeIntervalSince1970-hbStamp : 999.0
  let stalePlaying=sharedPlaying && hbAge0>15
  var playing=sharedPlaying && !stalePlaying
  var el=base+(playing ? max(0,date.timeIntervalSince1970-stamp):0)
  if stalePlaying && hbStamp>0{ el=base+max(0,hbStamp-stamp) }
  // tap-delay test: fresh tap-state wins over stale shared defaults.
  // Ignored once a clearly newer bridge write (force/verify revert,
  // stamp > tapStamp+0.3) disagrees, so a mismatch revert is final.
  var tapStamp=0.0; var tapDesired:Bool?=nil
  if let dir=FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:groupID),
     let t=try? String(contentsOf:dir.appendingPathComponent("tap-state.txt"),encoding:.utf8){
   let parts=t.split(separator:" ")
   if parts.count>=2{ tapStamp=Double(parts[0]) ?? 0; tapDesired=(parts[1]=="1") }
  }
  let tapAge=tapStamp>0 ? date.timeIntervalSince1970-tapStamp : 999.0
  let bridgeNewer=stamp>tapStamp+0.3
  let tapFresh=tapDesired != nil && tapAge>=0 && tapAge<3 && !bridgeNewer
  var tapApplied=false
  if tapFresh,let td=tapDesired,td != playing{
   tapApplied=true
   if td{ playing=true; el=base+max(0,date.timeIntervalSince1970-tapStamp) }
   else{ playing=false; el=base+max(0,tapStamp-stamp) }
  }
  let tapLyricSkip=tapFresh && tapAge<1.5 // optimistic morph first; full 44s lyric timeline rebuilt after (policy 1.8s + bridge tap-lyric-rebuild 3s)
  if dur>0{el=min(el,dur)}
  let img:UIImage? = loadCover(d?.string(forKey:"coverName"))
  let rgb:(Double,Double,Double) = (d?.bool(forKey:"hasCoverBlend") == true)
   ? (d?.double(forKey:"coverBlendR") ?? 0.85, d?.double(forKey:"coverBlendG") ?? 0.55, d?.double(forKey:"coverBlendB") ?? 0.55)
   : blendDominant(img)
  // bridge26 hybrid: paused tap direct-plays while the app is still
  // alive (fresh heartbeat), and only becomes a Link that opens Coda
  // once the app is suspended (stale heartbeat) or a direct attempt
  // got no ack (tapLink flag set by the intent).
  let hbAge=hbAge0
  let tapLink=(!playing) && (hbAge>3 || (d?.bool(forKey:"tapLink") ?? false))
  let plog="\(playing)|\(tapLink)|\(stalePlaying)|\(d?.string(forKey:"title") ?? "")|\(stamp)"; if plog != lastProviderLog{ lastProviderLog=plog; wlog("provider load tapMode=\(playing ? "pause-button" : (tapLink ? "paused-link-open" : "paused-direct-play")) heartbeatAge=\(String(format:"%.2f",hbAge)) playing=\(playing) sharedPlaying=\(sharedPlaying) stalePlaying=\(stalePlaying) title=\(d?.string(forKey:"title") ?? "") artist=\(d?.string(forKey:"artist") ?? "") album=\(d?.string(forKey:"album") ?? "") stampAge=\(date.timeIntervalSince1970-stamp) elapsed=\(el) dur=\(dur) endOffset=\(dur>0 ? date.timeIntervalSince1970-(stamp+(dur-base)) : -999) reloadDelay=\(date.timeIntervalSince1970-(d?.double(forKey:"reloadFireStamp") ?? 0)) policyDelay=\(date.timeIntervalSince1970-(d?.double(forKey:"nextPolicyStamp") ?? date.timeIntervalSince1970)) group=\(groupID) groupSrc=\(groupSource) container=\(FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:groupID) != nil) cover=\(img != nil) coverName=\(d?.string(forKey:"coverName") ?? "") ios=\(ProcessInfo.processInfo.operatingSystemVersionString)") }
  return Entry(date:date,title:d?.string(forKey:"title") ?? "暂无播放",artist:d?.string(forKey:"artist") ?? "Coda",album:d?.string(forKey:"album") ?? "",elapsed:el,duration:dur,playing:playing,cover:img,tapLink:tapLink,bgMode:min(max(d?.object(forKey:"widgetBackgroundMode") == nil ? 3 : (d?.integer(forKey:"widgetBackgroundMode") ?? 3),0),3),spinMode:min(max(d?.object(forKey:"widgetSpinMode") == nil ? 2 : (d?.integer(forKey:"widgetSpinMode") ?? 2),0),2),lyric:playing ? (d?.string(forKey:"lyricLine") ?? "") : "",showLyrics:d?.bool(forKey:"widgetLyricsEnabled") ?? false,tapLyricSkip:tapLyricSkip,mediumSpinMode:min(max(d?.object(forKey:"widgetMediumSpinMode") == nil ? 0 : (d?.integer(forKey:"widgetMediumSpinMode") ?? 0),0),2),squareCover:(d?.object(forKey:"widgetMediumSquareCover") == nil ? true : (d?.bool(forKey:"widgetMediumSquareCover") ?? true)),largeSpinMode:min(max(d?.object(forKey:"widgetLargeSpinMode") == nil ? 2 : (d?.integer(forKey:"widgetLargeSpinMode") ?? 2),0),2),playbackModeRaw:d?.string(forKey:"playbackMode") ?? "listLoop",playbackModeTitle:d?.string(forKey:"playbackModeTitle") ?? "循环",playbackModeSymbol:d?.string(forKey:"playbackModeSymbol") ?? "repeat",liked:d?.bool(forKey:"liked") ?? false,activePlaylistTitle:d?.string(forKey:"activePlaylistTitle") ?? "",blendR:rgb.0,blendG:rgb.1,blendB:rgb.2)
 }

 // v2.2 test: whole-song lyric schedule written by the bridge
 // (lyricSchedule JSON [[time,text],...], trusted only for the
 // song it was read for). Future lines inside the 45s heartbeat
 // expiry window are pre-scheduled as timeline entries, so lyrics
 // advance with no background wake (unchanged bundle ID included);
 // policy/heartbeat renewals roll the window forward. Long lines
 // get stepped offset entries so the tail scrolls into view like
 // the lock screen. Window restored to the formal 44s / cap 28:
 // the 16s shrink broke unchanged-ID lyric follow (owner device
 // verdict: a few lines then no refresh). Tap delay is handled
 // instead by the optimistic tap timeline (tapLyricSkip: current
 // line only, morph first) plus a background rebuild of the full
 // 44s timeline after the morph (policy 1.8s, bridge reload at
 // tap+3s), and by trimming far long-line step entries below.
 // Policy renews at 22.5s (formal), leaving ~21s of entries in
 // hand if a renewal is deferred.
 func lyricEntries(now:Date,e:Entry,family:WidgetFamily,window:Double)->[Entry]{
  guard e.playing,e.showLyrics,e.duration>0,window>0 else{return []}
  let medium0=family == .systemMedium
  let large0=family == .systemLarge
  // v2.5 lyric-scroll fix (owner: long lines still never scroll):
  // measure with the real font at the real text width. The old
  // estimate (CJK=fontSize, else 0.55*fontSize, avail 148/160)
  // judged lines that overflow the actual box (small w-20=138,
  // medium text column ~152) as fitting, so no step entries were
  // ever scheduled for them.
  let font0=UIFont.systemFont(ofSize:medium0 ? 17 : large0 ? 20 : 13,weight:medium0 ? .semibold : .medium)
  let avail0:Double=medium0 ? 152 : large0 ? 318 : 138
  func isLong(_ txt:String)->Bool{(txt as NSString).size(withAttributes:[.font:font0]).width>avail0}
  // No usable whole-song schedule (missing, title/duration
  // mismatch, unparseable): the current line still scrolls.
  // Schedule offset steps from now; the next line change or
  // renewal rebuild replaces this timeline. Before, this path
  // returned [] and a long line stayed truncated forever while
  // per-line reloads kept advancing the text.
  func fallbackSteps(_ why:String)->[Entry]{
   guard isLong(e.lyric) else{
    wlog("provider lyric-fallback why=\(why) long=0 lyric=\(e.lyric) family=\(family)"); return []}
   var out:[Entry]=[]
   for (frac,at) in [(0.45,0.8),(0.8,1.6),(1.0,2.4)] where at<window{
    out.append(e.derived(date:now.addingTimeInterval(at),elapsed:e.elapsed+at,playing:true,tapLink:false,lyric:e.lyric,lyricOffset:frac))
   }
   wlog("provider lyric-fallback why=\(why) long=1 steps=\(out.count) lyric=\(e.lyric) family=\(family)")
   return out
  }
  let d=UserDefaults(suiteName:groupID)
  guard let json=d?.string(forKey:"lyricSchedule"),!json.isEmpty,
        let data=json.data(using:.utf8),
        let raw=(try? JSONSerialization.jsonObject(with:data)) as? [[Any]] else{return fallbackSteps("no-schedule")}
  let forTitle=d?.string(forKey:"lyricScheduleForTitle") ?? ""
  let forDur=d?.double(forKey:"lyricScheduleForDuration") ?? 0
  if !forTitle.isEmpty && forTitle != e.title{return fallbackSteps("title-mismatch")}
  if forDur>0 && abs(forDur-e.duration)>2{return fallbackSteps("dur-mismatch")}
  var lines:[(Double,String)]=[]
  for pair in raw where pair.count>=2{
   if let t=(pair[0] as? NSNumber)?.doubleValue,let txt=pair[1] as? String,!txt.isEmpty{lines.append((t,txt))}
  }
  lines.sort{$0.0<$1.0}
  guard !lines.isEmpty else{return fallbackSteps("empty-schedule")}
  var out:[Entry]=[]
  for i in lines.indices{
   let (t,txt)=lines[i]
   let startIn=t-e.elapsed
   let nextT=i+1<lines.count ? lines[i+1].0 : e.duration
   if nextT<=e.elapsed+0.05{continue}
   if startIn>window{break}
   let lineDur=max(0.5,nextT-t)
   if startIn>0.05{
    let en=e.derived(date:now.addingTimeInterval(startIn),elapsed:t,playing:true,tapLink:false,lyric:txt,lyricOffset:0)
    out.append(en)
   }
   // long line: step the offset early so the hidden tail is fully
   // revealed by ~55% of the line (owner: tail was sung before the
   // old 35/60/85% steps reached it). Same 3 steps, earlier.
   if isLong(txt) && lineDur>1{ // v2.5: schedule steps for every long line in window; far-line deferral left super-long lines unscrolling when renewal was deferred
    let steps:[(Double,Double)]=[(0.45,0.18),(0.8,0.38),(1.0,0.55)]
    // line already playing: its current offset is baked into the
    // first entry by getTimeline (currentLyricOffset). The old
    // +0.1s jump entry sat 0.1s after the first entry and could
    // be coalesced away on every frequent rebuild, leaving the
    // line at offset 0 for its whole duration.
    for (frac,at) in steps{
     let stepIn=startIn+lineDur*at
     if stepIn<=0.05{continue}
     if stepIn>window{break}
     out.append(e.derived(date:now.addingTimeInterval(stepIn),elapsed:t+lineDur*at,playing:true,tapLink:false,lyric:txt,lyricOffset:frac))
    }
   }
   if out.count>=36{break}
  }
  out.sort{$0.date<$1.date}
  var dedup:[Entry]=[]
  for en in out{
   if let last=dedup.last,en.date.timeIntervalSince(last.date)<0.4{dedup[dedup.count-1]=en}else{dedup.append(en)}
  }
  out=dedup
  if out.count>36{out=Array(out.prefix(36))}
  if !out.isEmpty{wlog("provider lyric-entries count=\(out.count) steps=\(out.filter{$0.lyricOffset>0}.count) window=\(window) elapsed=\(e.elapsed) curOffset=\(e.lyricOffset) title=\(e.title) family=\(family)")}
  return out
 }
 // current scheduled lyric for the entry being rendered now
 func scheduledLyric(e:Entry)->String?{
  guard e.playing,e.showLyrics else{return nil}
  let d=UserDefaults(suiteName:groupID)
  guard let json=d?.string(forKey:"lyricSchedule"),!json.isEmpty,
        let data=json.data(using:.utf8),
        let raw=(try? JSONSerialization.jsonObject(with:data)) as? [[Any]] else{return nil}
  let forTitle=d?.string(forKey:"lyricScheduleForTitle") ?? ""
  if !forTitle.isEmpty && forTitle != e.title{return nil}
  var cur:String?=nil
  for pair in raw where pair.count>=2{
   if let t=(pair[0] as? NSNumber)?.doubleValue,let txt=pair[1] as? String{
    if t<=e.elapsed+0.05{cur=txt}else{break}
   }
  }
  return cur
 }
 // offset the currently-playing long line should already show,
 // from its progress through the schedule. Baked into the first
 // timeline entry so a rebuild mid-line renders scrolled at
 // once instead of depending on a near-immediate step entry.
 func currentLyricOffset(e:Entry,family:WidgetFamily)->Double{
  guard e.playing,e.showLyrics,!e.lyric.isEmpty else{return 0}
  let medium=family == .systemMedium
  let large=family == .systemLarge
  let font=UIFont.systemFont(ofSize:medium ? 17 : large ? 20 : 13,weight:medium ? .semibold : .medium)
  let avail:Double=medium ? 152 : large ? 318 : 138
  guard (e.lyric as NSString).size(withAttributes:[.font:font]).width>avail else{return 0}
  let d=UserDefaults(suiteName:groupID)
  guard let json=d?.string(forKey:"lyricSchedule"),!json.isEmpty,
        let data=json.data(using:.utf8),
        let raw=(try? JSONSerialization.jsonObject(with:data)) as? [[Any]] else{return 0}
  var lines:[(Double,String)]=[]
  for pair in raw where pair.count>=2{
   if let t=(pair[0] as? NSNumber)?.doubleValue,let txt=pair[1] as? String,!txt.isEmpty{lines.append((t,txt))}
  }
  lines.sort{$0.0<$1.0}
  for i in lines.indices{
   let (t,txt)=lines[i]
   let nextT=i+1<lines.count ? lines[i+1].0 : e.duration
   if t<=e.elapsed+0.05 && nextT>e.elapsed && txt==e.lyric{
    let lineDur=max(0.5,nextT-t)
    guard lineDur>1 else{return 0}
    let prog=(e.elapsed-t)/lineDur
    var frac=0.0
    for (f,at) in [(0.45,0.18),(0.8,0.38),(1.0,0.55)] where prog>=at{frac=f}
    return frac
   }
  }
  return 0
 }
 func placeholder(in context:Context)->Entry{wlog("provider placeholder family=\(context.family)"); return Entry(date:Date(),title:"Coda",artist:"",album:"",elapsed:0,duration:0,playing:false,cover:nil,tapLink:false,bgMode:3,spinMode:2)}
 func getSnapshot(in context:Context,completion:@escaping(Entry)->Void){let e=load(Date()); wlog("provider snapshot playing=\(e.playing) title=\(e.title) elapsed=\(e.elapsed)"); completion(e)}
 func getTimeline(in context:Context,completion:@escaping(Timeline<Entry>)->Void){
  // bridge17: owner directed dropping the 1s renewal experiment
  // (bridge16 device verdict: 1s renewal had no effect). Back to long
  // policy: renew at song end +2s while playing, 3600s otherwise, so
  // no refresh budget is burned. Provider wake logging retained.
  // Also pre-schedule an end entry at song end (paused, elapsed=duration)
  // so if provider is not woken, widget stops at end instead of spinning
  // empty past the total time; timer text interval already caps there.
  let now=Date()
  func normalizeEntries(_ list:[Entry])->[Entry]{
   let sorted=list.sorted{$0.date<$1.date}
   var out:[Entry]=[]
   for item in sorted{
    if let last=out.last, abs(item.date.timeIntervalSince(last.date))<0.05{
     out[out.count-1]=item
    }else{
     out.append(item)
    }
   }
   return out
  }
  func done(_ t:Timeline<Entry>){
   let normalized=normalizeEntries(t.entries)
   completion(Timeline(entries:normalized,policy:t.policy))
  }
  var e=load(now)
  if e.playing,e.showLyrics,let sl=scheduledLyric(e:e),!sl.isEmpty{e.lyric=sl}
  if e.playing,e.showLyrics{e.lyricOffset=currentLyricOffset(e:e,family:context.family)}
  let d=UserDefaults(suiteName:groupID)
  // v2.1 kill fix: while playing, pre-schedule a paused full-cover
  // entry expiryIn seconds out. If the host is killed, its 1s
  // heartbeat stops and nothing reloads the timeline, so this entry
  // is what flips the widget back to paused. While the host lives,
  // the bridge reloads the timeline every 15s during background
  // playback (heartbeat-expiry-renew) and the policy below renews
  // at 22.5s, pushing the expiry forward long before it can fire, so
  // normal background playback never reaches it. The predicted
  // next-track entry is kept in every timeline (bridge18).
  let expiryIn=45.0
  // Tap morph first (owner direction): a timeline built within
  // 1.5s of a tap carries no future lyric entries, only the
  // current line, so the optimistic play/pause morph renders at
  // once; the full 44s lyric timeline is then rebuilt in the
  // background (policy 1.8s below + bridge tap-lyric-rebuild
  // reload at tap+3s). Normal lyric window 44s / cap 28, formal.
  let lyricWindow=e.tapLyricSkip ? 0.0 : 44.0
  func pausedEntry(_ src:Entry,at date:Date,elapsed:Double)->Entry{
   src.derived(date:date,elapsed:elapsed,playing:false,tapLink:true,lyric:"",lyricOffset:0)
  }
  if e.playing && e.duration>0{
   let endIn=max(0,e.duration-e.elapsed)
   let renewIn=min(endIn+2,e.tapLyricSkip&&e.showLyrics ? 1.8 : 22.5)
   d?.set(now.timeIntervalSince1970+renewIn,forKey:"nextPolicyStamp"); d?.synchronize()
   if endIn>0,let next=loadNext(now.addingTimeInterval(endIn),current:e){
    if endIn>expiryIn{
     let expiry=pausedEntry(e,at:now.addingTimeInterval(expiryIn),elapsed:min(e.duration,e.elapsed+expiryIn))
     let nextExpiry=pausedEntry(next,at:now.addingTimeInterval(endIn+expiryIn),elapsed:next.duration>0 ? min(next.duration,expiryIn) : expiryIn)
     wlog("provider timeline entries=4 playing=true title=\(e.title) elapsed=\(e.elapsed) policy=heartbeatExpiry renewIn=\(renewIn) endIn=\(endIn) expiryIn=\(expiryIn) nextTitle=\(next.title) nextDur=\(next.duration) nextCover=\(next.cover != nil) family=\(context.family)")
     done(Timeline(entries:[e]+lyricEntries(now:now,e:e,family:context.family,window:lyricWindow)+[expiry,next,nextExpiry],policy:.after(now.addingTimeInterval(renewIn))))
    }else{
     let nextExpiry=pausedEntry(next,at:now.addingTimeInterval(endIn+expiryIn),elapsed:next.duration>0 ? min(next.duration,expiryIn) : expiryIn)
     wlog("provider timeline entries=3 playing=true title=\(e.title) elapsed=\(e.elapsed) policy=heartbeatExpiry renewIn=\(renewIn) endIn=\(endIn) expiryIn=\(expiryIn) nextTitle=\(next.title) nextDur=\(next.duration) nextCover=\(next.cover != nil) family=\(context.family)")
     done(Timeline(entries:[e]+lyricEntries(now:now,e:e,family:context.family,window:min(max(endIn-0.5,0),lyricWindow))+[next,nextExpiry],policy:.after(now.addingTimeInterval(renewIn))))
    }
    return
   }
   if endIn>expiryIn{
    let expiry=pausedEntry(e,at:now.addingTimeInterval(expiryIn),elapsed:min(e.duration,e.elapsed+expiryIn))
    wlog("provider timeline entries=2 playing=true title=\(e.title) elapsed=\(e.elapsed) policy=heartbeatExpiry renewIn=\(renewIn) endIn=\(endIn) expiryIn=\(expiryIn) next=none family=\(context.family)")
    done(Timeline(entries:[e]+lyricEntries(now:now,e:e,family:context.family,window:lyricWindow)+[expiry],policy:.after(now.addingTimeInterval(renewIn))))
   }else{
    // Song ends before the expiry point: paused-at-end entry as
    // before (tapLink=false; policy wake at end+2 re-renders with
    // the real state, stale-heartbeat load() covers a killed host).
    let endEntry=e.derived(date:now.addingTimeInterval(endIn),elapsed:e.duration,playing:false,tapLink:false,lyric:"",lyricOffset:0)
    wlog("provider timeline entries=2 playing=true title=\(e.title) elapsed=\(e.elapsed) policy=afterSongEnd renewIn=\(renewIn) endIn=\(endIn) endEntry=pausedAtEnd next=none family=\(context.family)")
    done(Timeline(entries:[e]+lyricEntries(now:now,e:e,family:context.family,window:min(max(endIn-0.5,0),lyricWindow))+[endEntry],policy:.after(now.addingTimeInterval(renewIn))))
   }
  }else if e.playing{
   let renewIn=22.5
   d?.set(now.timeIntervalSince1970+renewIn,forKey:"nextPolicyStamp"); d?.synchronize()
   let expiry=pausedEntry(e,at:now.addingTimeInterval(expiryIn),elapsed:e.elapsed+expiryIn)
   wlog("provider timeline entries=2 playing=true title=\(e.title) elapsed=\(e.elapsed) policy=heartbeatExpiry renewIn=\(renewIn) expiryIn=\(expiryIn) dur=0 family=\(context.family)")
   done(Timeline(entries:[e,expiry],policy:.after(now.addingTimeInterval(renewIn))))
  }else if !e.tapLink{
   // App may suspend seconds after pausing; pre-schedule the Link
   // form so a later tap opens Coda without needing a provider wake.
   let linkDate=now.addingTimeInterval(8)
   let linkEntry=e.derived(date:linkDate,elapsed:e.elapsed,playing:false,tapLink:true,lyric:"",lyricOffset:0)
   wlog("provider timeline entries=2 playing=false tapMode=paused-direct-play->paused-link-open in=8 title=\(e.title) elapsed=\(e.elapsed) policy=after3600 family=\(context.family)")
   done(Timeline(entries:[e,linkEntry],policy:.after(now.addingTimeInterval(3600))))
  }else{
   wlog("provider timeline entries=1 playing=false tapMode=paused-link-open title=\(e.title) elapsed=\(e.elapsed) policy=after3600 family=\(context.family)")
   done(Timeline(entries:[e],policy:.after(now.addingTimeInterval(3600))))
  }
 }
}
func fmt(_ s:Double)->String{let v=max(0,Int(s));return String(format:"%d:%02d",v/60,v%60)}
struct DigitText:View{var text:String
 var body:some View{HStack(spacing:0){ForEach(Array(text.enumerated()),id:\.offset){i,ch in Text(String(ch)).monospacedDigit().id("\(i)-\(ch)").transaction{tx in tx.animation=nil}.contentTransition(.identity)}}}}
struct TimeView:View{var entry:Entry;var size:CGFloat;var color:Color
 var body:some View{HStack(spacing:0){
  if entry.playing && entry.duration>0{
   // system-driven per-second progress, no timeline entries needed.
   // Timer text is greedy: unconstrained it stretches elapsed/total to
   // the widget edges (bridge13), and fixedSize made small blank and
   // medium lose the time row (bridge14, device-proven). Give it a
   // bounded frame sized to the digit count instead: finite proposal,
   // elapsed/total stay side by side as in bridge12.
   Text(timerInterval:entry.date.addingTimeInterval(-entry.elapsed)...entry.date.addingTimeInterval(entry.duration-entry.elapsed),countsDown:false,showsHours:false).monospacedDigit().lineLimit(1).frame(width:CGFloat(fmt(entry.duration).count)*size*0.62+2,alignment:.leading).clipped()
  }else{
   DigitText(text:fmt(entry.elapsed))
  }
  Text(" / ").monospacedDigit()
  DigitText(text:fmt(entry.duration))
 }.font(.system(size:size)).foregroundColor(color)}}

// v2.3 test fix: ＜ ＞ flank the time in its own row. Colour is
// gray that follows the background verdict (dark bg light gray,
// light bg dark gray, owner direction), never fixed light gray.
// Buttons sit above the full-area toggle layer; only their frames
// skip, everywhere else still play/pause.
struct TimeRow:View{var entry:Entry;var size:CGFloat;var color:Color;var playing:Bool;var leadingGlyph:Bool=false;var rowWidth:CGFloat=0
 // Layout height is the original time-text height (size+2), NOT the
 // button height: the taller row pushed the small widget's
 // title/subtitle up from their formal position (owner report).
 // Each skip slot keeps its 22x20 layout frame so glyph and time
 // positions never move; the button itself is a 44x44 hit frame
 // centred on the slot (overlay, glyph drawn in the original
 // 22x20 box inside it). Outside the two 44x44 boxes every tap
 // still reaches the full-area play/pause layer below.
 // Medium only (leadingGlyph, owner screenshot): the ＜ glyph is
 // leading-aligned in its slot so the row's left edge matches the
 // title/artist column, but the full-width glyph is ~12pt wide,
 // so a 22pt slot left a 22-12+2=12pt gap to the time against
 // 2+(22-12)/2=7pt on the centred ＞ side. The medium left slot
 // is 17pt instead: gap 17-12+2=7pt, equal both sides. The glyph
 // itself does not move (still at the column's left edge, same
 // size); the time and ＞ shift 5pt left. The 44x44 hit frame is
 // offset +2.5pt so it stays exactly where it was, centred on
 // the old 22pt slot. Small widget layout is untouched.
 var leadW:CGFloat{leadingGlyph ? 20 : 24}
 var body:some View{HStack(spacing:3){
  if playing{
   Color.clear.frame(width:leadW,height:20).overlay{
    widgetPrevTrackControl{
     Image(systemName:"backward.fill")
      .font(.system(size:max(10,size-2),weight:.semibold))
      .foregroundColor(color)
      .frame(width:24,height:20,alignment:leadingGlyph ? .leading : .center)
      .background(color.opacity(0.12),in:Capsule())
      .frame(width:44,height:44)
      .contentShape(Rectangle())
    }.offset(x:leadingGlyph ? 2 : 0)
   }
  }else{Color.clear.frame(width:leadW,height:20).allowsHitTesting(false)}
  TimeView(entry:entry,size:size,color:color).allowsHitTesting(false)
  if playing{
   Color.clear.frame(width:24,height:20).overlay{
    widgetNextTrackControl{
     Image(systemName:"forward.fill")
      .font(.system(size:max(10,size-2),weight:.semibold))
      .foregroundColor(color)
      .frame(width:24,height:20)
      .background(color.opacity(0.12),in:Capsule())
      .frame(width:44,height:44)
      .contentShape(Rectangle())
    }
   }
  }else{Color.clear.frame(width:24,height:20).allowsHitTesting(false)}
 }.frame(height:size+2).frame(width:rowWidth>0 ? rowWidth : nil,alignment:.leading)}}
// v2.1 融色: saturation-weighted average of a 24x24 downsample.
func blendDominant(_ img:UIImage?)->(Double,Double,Double){
 guard let cg=img?.cgImage else{return (0.85,0.55,0.55)}
 let n=24; var px=[UInt8](repeating:0,count:n*n*4)
 guard let ctx=CGContext(data:&px,width:n,height:n,bitsPerComponent:8,bytesPerRow:n*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else{return (0.85,0.55,0.55)}
 ctx.draw(cg,in:CGRect(x:0,y:0,width:n,height:n))
 var r=0.0,g=0.0,b=0.0,ws=0.0
 for i in 0..<(n*n){
  let cr=Double(px[i*4])/255,cg2=Double(px[i*4+1])/255,cb=Double(px[i*4+2])/255
  let mx=max(cr,cg2,cb),mn=min(cr,cg2,cb)
  let wgt=0.25+(mx-mn)*2.0
  r+=cr*wgt; g+=cg2*wgt; b+=cb*wgt; ws+=wgt
 }
 if ws<=0{return (0.85,0.55,0.55)}
 return (r/ws,g/ws,b/ws)
}

// v2.2 test: long lyric line scrolls like the lock screen. The
// provider pre-schedules offset steps; here the text is laid out
// at full width, clipped to the available width and shifted left
// by lyricOffset of the overflow. Short lines render as before.
struct ScrollTitle:View{
 var entry:Entry;var size:CGFloat;var weight:Font.Weight;var color:Color;var avail:CGFloat;var centered:Bool
 var body:some View{
  let text=entry.displayTitle
  let font=UIFont.systemFont(ofSize:size,weight:weight == .semibold ? .semibold : .medium)
  let tw=(text as NSString).size(withAttributes:[.font:font]).width
  if entry.lyricActive && tw>avail{
   // v2.2 fix2 (owner: short text also shifted left): the text
   // area is a fixed avail-wide box (invisible base text sets its
   // height); the full-width line lives in an overlay aligned to
   // the box's leading edge and scrolls inside it, clipped to
   // the box. Overlay never affects layout, so neither the text
   // area nor the disc can move, long or short.
   Text(text).font(.system(size:size,weight:weight)).lineLimit(1)
    .opacity(0)
    .frame(width:avail,alignment:.leading)
    .overlay(alignment:.leading){
     Text(text).font(.system(size:size,weight:weight)).foregroundColor(color).lineLimit(1)
      .fixedSize(horizontal:true,vertical:false)
      .offset(x:-(tw-avail)*entry.lyricOffset)
    }
    .clipped()
  }else{
   Text(text).font(.system(size:size,weight:weight)).foregroundColor(color)
    .lineLimit(centered ? 1 : 2)
    .multilineTextAlignment(centered ? .center : .leading)
    .frame(width:avail,alignment:centered ? .center : .leading)
    .clipped()
  }
 }
}
struct WidgetView:View{
 var entry:Entry
 @Environment(\.widgetFamily) var family
 @Environment(\.colorScheme) var scheme
 @Environment(\.widgetRenderingMode) var renderingMode
 @Environment(\.redactionReasons) var redaction
 // v2.0 小组件背景: 0=跟随系统 1=深色模式 2=浅色模式
 // v2.1 test 融色模式(3): 封面主色柔和渐变(参考专辑页粉红橙),
 // 浅/饱和封面走粉彩深字, 深封面走深色渐变白字, 保证可读.
 // 暂停全屏封面不变(渐变只在封面下), 过渡动画不动.
 var blend:Bool{entry.bgMode == 3}
 var blendRGB:(Double,Double,Double){(entry.blendR,entry.blendG,entry.blendB)}
 var blendLum:Double{let c=blendRGB; return 0.2126*c.0+0.7152*c.1+0.0722*c.2}
 var blendDark:Bool{blendLum < 0.32}
 var darkBG:Bool{ blend ? blendDark : ((entry.bgMode == 1) || ((entry.bgMode != 2) && (scheme == .dark))) }
 var bg:Color{darkBG ? .black : .white}
 var fg:Color{darkBG ? .white : .black}
 var subFG:Color{blend ? fg.opacity(0.62) : .gray}
 func mix(_ c:(Double,Double,Double),_ t:(Double,Double,Double),_ f:Double)->Color{
  Color(red:c.0+(t.0-c.0)*f,green:c.1+(t.1-c.1)*f,blue:c.2+(t.2-c.2)*f)}
 var blendGradient:LinearGradient{
  let c=blendRGB
  if blendDark{
   return LinearGradient(colors:[mix(c,(0,0,0),0.25),mix(c,(0,0,0),0.55),mix(c,(0,0,0),0.78)],startPoint:.topLeading,endPoint:.bottomTrailing)
  }
  // pastel like album page: pale tint top, soft main colour, slightly deeper bottom
  return LinearGradient(colors:[mix(c,(1,1,1),0.72),mix(c,(1,1,1),0.42),mix(c,(1,1,1),0.18)],startPoint:.topLeading,endPoint:.bottomTrailing)
 }
 // bridge20: morph tuned frame-by-frame against the reference video.
 // Reference pause is ~0.6s, strongly decelerating: the SAME cover
 // image travels down from the disc position, scales 1.5x -> 1x and
 // its circular clip opens into the full square; text blurs out in
 // the first ~0.3s. Resume is the reverse, text fading in late.
 // bridge19 crossfaded two differently-scaled layers over 0.9s
 // easeInOut, which read as a ghostly dissolve. Here the paused
 // layer starts exactly at the disc's geometry (same scale, centre
 // and circular clip) and morphs as one image; the rotating disc
 // layer only fades in the first 0.18s so the upright cover takes
 // over without a visible double image. Separate animation specs
 // per property: morph 0.65s custom decelerating curve, disc fade
 // out 0.18s on pause but IN delayed 0.45s on resume (owner: the
 // resume-to-vinyl transition was the weak one; fading the rotating
 // disc in early showed its angle snapping against the upright
 // cover, so it now appears only once the morph has shrunk to disc
 // geometry and rotation picks up from there), text out 0.3s /
 // in 0.4s delayed 0.25s.
 var morph:Animation{.timingCurve(0.25,0.9,0.3,1.0,duration:0.65)}
 var body:some View{
  let _=logRender(family:family,mode:renderingMode,redacted:redaction,entry:entry)
  GeometryReader{g in
   let w=g.size.width,h=g.size.height
   let playing=entry.playing
   let medium=family == .systemMedium
   let large=family == .systemLarge || family == .systemExtraLarge
   let extraLarge=family == .systemExtraLarge
   let squareCover=medium && entry.mediumSpinMode==0 && entry.squareCover
   // v2.5 test (owner 2026-12-24): large spin off shows a rectangular
   // cover (inset 14, rounded, upper area) instead of the disc.
   let largeRect=large && entry.largeSpinMode==0
   let largeRectH:CGFloat=max(120,h-122)
   let largeRectRadius:CGFloat=max(0,(ProcessInfo.processInfo.operatingSystemVersion.majorVersion>=26 ? 28 : 22)-14)
   // v2.5 test pad fix (owner 2026-12-24): iPad systemLarge is
   // square (h==w, 306-379pt) while iPhone large is taller than
   // wide (h=w+16/18). Disc diameter 1.5w centred at y=0 bottoms
   // at 0.75w; text block is bottom-anchored, so on square pad
   // sizes the disc arc overlaps the title. Lift disc+morph+tap
   // line together only when square-ish (h<=w+1); iPhone geometry
   // (h>w) is byte-for-byte the previous layout. Lift restores
   // ~10pt clearance above the text block at every pad width.
   let largeLift:CGFloat=(large && h<=w+1) ? max(16,w*0.75-h+102) : 0
   // v2.3 test fix (owner screenshot): square cover was h*0.92 tall
   // (top/bottom inset ~0.04h, ~7pt at h=170) against a 14pt left
   // inset, radius 16 unrelated to the widget corner. Now inset is
   // 14pt on top/bottom/left alike, cover side h-28 (142pt at
   // h=170), radius = outer radius - inset (iOS 26+ outer ~28pt
   // measured on device screenshot -> 14pt; earlier ~22 -> 8pt),
   // concentric with the widget corner. Text column widens by the
   // shrink, nothing is squeezed. Round vinyl keeps h*0.92 exactly.
   let coverInset:CGFloat=14
   let mediumCover:CGFloat=squareCover ? h-2*coverInset : h*0.92
   let outerRadius:CGFloat=ProcessInfo.processInfo.operatingSystemVersion.majorVersion>=26 ? 28 : 22
   let squareRadius:CGFloat=max(0,outerRadius-coverInset)
   let textAvail=max(80,w-coverInset-mediumCover-14-coverInset)
   // Time/buttons gray follows the same dark/light verdict as the
   // title: dark background light gray, light background dark gray.
   let timeColor=darkBG ? Color(white:0.72) : Color(white:0.38)
   // Paused-layer geometry in the playing state = disc geometry.
   // Small: disc diameter 1.5w centred at y=-0.16w. Medium: disc
   // diameter 0.92h at left, centre x=14+0.46h. The full-cover
   // image (frame w x h, scaledToFill) is scaled/clipped/offset to
   // coincide with the disc, then morphs to scale 1, offset 0,
   // corner radius 0 (widget container clips the corners).
   let discScale:CGFloat=medium ? (h*0.92)/w : 1.5
   let discDX:CGFloat=medium ? (14+h*0.46)-w/2 : 0
   let discDY:CGFloat=medium ? 0 : (large ? -h/2 : -w*0.16-h/2)
   let openRectH:CGFloat=(large && largeRect) ? (14+largeRectH) : (large ? max(0,w*0.559017-largeLift) : w*0.399017)
   let extraLargeCover:CGFloat=min(h-48,w*0.36)
   if extraLarge{
    HStack(spacing:22){
     Link(destination:URL(string:"coda-widget://open")!){
      if let img=entry.cover{
       Image(uiImage:img).accentedFullColor()
        .frame(width:extraLargeCover,height:extraLargeCover)
        .clipShape(RoundedRectangle(cornerRadius:entry.largeSpinMode==0 ? 22 : extraLargeCover/2,style:.continuous))
        .modifier(SpinMod(period:entry.largeSpinMode==0 ? 0 : (entry.largeSpinMode==2 ? 150 : 120)))
        .shadow(color:.black.opacity(0.22),radius:14,y:6)
      }else{
       RoundedRectangle(cornerRadius:22,style:.continuous)
        .fill(fg.opacity(0.08))
        .frame(width:extraLargeCover,height:extraLargeCover)
        .overlay(Image(systemName:"music.note").font(.system(size:56)).foregroundColor(subFG))
      }
     }
     VStack(alignment:.leading,spacing:12){
      if !entry.activePlaylistTitle.isEmpty{
       HStack(spacing:5){
        Image(systemName:"music.note.list").font(.system(size:11,weight:.semibold))
        Text(entry.activePlaylistTitle).font(.system(size:12,weight:.semibold)).lineLimit(1)
       }
       .foregroundColor(subFG)
      }
      VStack(alignment:.leading,spacing:5){
       Text(entry.displayTitle).font(.system(size:26,weight:.bold)).foregroundColor(fg).lineLimit(2)
       Text(entry.subtitle).font(.system(size:16,weight:.medium)).foregroundColor(subFG).lineLimit(1)
      }
      TimeRow(entry:entry,size:15,color:timeColor,playing:playing,leadingGlyph:true)
      Spacer(minLength:4)
      HStack(spacing:8){
       widgetCyclePlaylistControl{
        Image(systemName:"music.note.list").font(.system(size:15,weight:.semibold)).foregroundColor(fg)
         .frame(width:40,height:40).background(fg.opacity(0.10),in:RoundedRectangle(cornerRadius:12,style:.continuous))
       }
       widgetPrevTrackControl{
        Image(systemName:"backward.fill").font(.system(size:18,weight:.semibold)).foregroundColor(fg)
         .frame(width:44,height:40).background(fg.opacity(0.10),in:RoundedRectangle(cornerRadius:12,style:.continuous))
       }
       widgetTogglePlayControl(playing:playing,tapLink:entry.tapLink){
        Image(systemName:playing ? "pause.fill" : "play.fill").font(.system(size:20,weight:.bold)).foregroundColor(fg)
         .codaSymbolReplaceTransition()
         .frame(width:54,height:40).background(fg.opacity(0.16),in:RoundedRectangle(cornerRadius:12,style:.continuous))
       }
       widgetNextTrackControl{
        Image(systemName:"forward.fill").font(.system(size:18,weight:.semibold)).foregroundColor(fg)
         .frame(width:44,height:40).background(fg.opacity(0.10),in:RoundedRectangle(cornerRadius:12,style:.continuous))
       }
       widgetCycleModeControl{
        Image(systemName:entry.playbackModeSymbol).font(.system(size:15,weight:.semibold))
         .codaSymbolReplaceTransition()
         .foregroundColor(fg)
         .frame(width:40,height:40)
         .background(fg.opacity(entry.playbackModeRaw=="sequential" ? 0.08 : 0.16),in:RoundedRectangle(cornerRadius:12,style:.continuous))
       }
       widgetToggleLikeControl{
        Image(systemName:entry.liked ? "heart.fill" : "heart").font(.system(size:16,weight:.semibold))
         .foregroundColor(entry.liked ? .red : fg)
         .codaSymbolReplaceTransition()
         .frame(width:40,height:40).background(fg.opacity(0.10),in:RoundedRectangle(cornerRadius:12,style:.continuous))
       }
      }
     }
     .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading)
    }
    .padding(22)
    .frame(width:w,height:h)
    .background{ if blend{blendGradient}else{bg} }
    .clipped()
    .unredacted().privacySensitive(false)
    .modifier(AdaptiveBG(bg:bg))
   }else{
   ZStack{
    if blend{blendGradient.frame(width:w,height:h)}else{bg.frame(width:w,height:h)}
    if let img=entry.cover{
     if medium{
      // bridge21 (owner device video, bridge20): medium morph layer
      // was the wide w x h image scaled by (0.92h)/w -- a wide pill
      // that never coincided with the left disc, so resume showed
      // pill + disc double ghost, an ellipse stretch (owner: "先变
      // 成椭圆了"), and paused could sit inset with a white border.
      // Medium now morphs ONE square image with uniform scale only
      // (never non-uniform frame stretch): playing = scaled to disc
      // diameter, circular clip, offset to disc centre, exactly
      // coinciding with the rotating disc; paused = scale 1, square
      // corners, width w+4 overscan, height overflow clipped by the
      // widget container, so the cover fills with no white border.
      // Clip is a true circle at every intermediate scale.
      Image(uiImage:img).accentedFullColor()
       .frame(width:w+4,height:w+4)
       .clipShape(RoundedRectangle(cornerRadius:playing ? (squareCover ? squareRadius/(mediumCover/(w+4)) : (w+4)/2) : 0,style:.continuous))
       .scaleEffect(playing ? mediumCover/(w+4) : 1.0)
       .offset(x:playing ? (coverInset+mediumCover/2)-w/2 : 0,y:0)
       .animation(morph,value:playing)
     }else if large{
      // v2.5 test ghost fix (owner screenshot 2026-12-24): large is
      // not square (h>w), so the old w x h morph layer clipped at
      // radius w/2 was a vertical capsule 1.5h tall, peeking below
      // the 1.5w disc as a coloured crescent. Morph from a square
      // w x w layer instead: playing disc = scale 1.5 circle exactly
      // coinciding with the disc; playing rect (spin off) = scaled
      // to the rect cover frame; paused = scale h/w, full-bleed.
      Image(uiImage:img).accentedFullColor().frame(width:w,height:w)
       .clipShape(largeRect ? MorphClipShape(insetX:playing ? 0 : (w-w*w/h)/2,insetY:playing ? (w-largeRectH*w/(w-28))/2 : 0,radius:playing ? largeRectRadius/((w-28)/w) : 0) : MorphClipShape(insetX:0,insetY:0,radius:playing ? w/2 : 0))
       .scaleEffect(playing ? (largeRect ? (w-28)/w : 1.5) : h/w)
       .offset(x:0,y:playing ? (largeRect ? (14+largeRectH/2)-h/2 : -h/2-largeLift) : 0)
       .animation(morph,value:playing)
     }else{
      Image(uiImage:img).accentedFullColor().frame(width:w,height:h)
       .clipShape(RoundedRectangle(cornerRadius:playing ? min(w,h)/2 : 0,style:.continuous))
       .scaleEffect(playing ? discScale : 1.0)
       .offset(x:playing ? discDX : 0,y:playing ? discDY : 0)
       .animation(morph,value:playing)
     }
    }
    widgetTogglePlayControl(playing:playing,tapLink:entry.tapLink){Color.clear.frame(width:w,height:h)}
    if let img=entry.cover{
     if medium{
      HStack(spacing:14){
       Image(uiImage:img).accentedFullColor().frame(width:mediumCover,height:mediumCover).clipShape(RoundedRectangle(cornerRadius:squareCover ? squareRadius : mediumCover/2,style:.continuous)).modifier(SpinMod(period:entry.mediumSpinMode==0 ? 0 : entry.mediumSpinMode==2 ? 50 : 30))
        .opacity(playing ? 1 : 0)
        .animation(playing ? .easeOut(duration:0.2).delay(0.45) : .easeOut(duration:0.18),value:playing)
        .layoutPriority(1).allowsHitTesting(false)
       VStack(alignment:.leading,spacing:5){ScrollTitle(entry:entry,size:17,weight:.semibold,color:fg,avail:textAvail,centered:false).allowsHitTesting(false);Text(entry.subtitle).font(.system(size:13)).foregroundColor(subFG).lineLimit(1).truncationMode(.tail).frame(width:textAvail,alignment:.leading).clipped().allowsHitTesting(false);TimeRow(entry:entry,size:13,color:timeColor,playing:playing,leadingGlyph:true,rowWidth:textAvail)}.frame(width:textAvail,alignment:.leading)
        .blur(radius:playing ? 0 : 6)
        .offset(x:playing ? 0 : -8)
        .opacity(playing ? 1 : 0)
        // bridge21: medium text must be fully gone before the cover
        // expands over it (video showed title ghosting on the cover)
        // and only return once the cover has shrunk back to the disc.
        .animation(playing ? .easeOut(duration:0.35).delay(0.35) : .easeIn(duration:0.18),value:playing)
      }.padding(.horizontal,14).frame(width:w,height:h)
     }else{
      if largeRect{
       Image(uiImage:img).accentedFullColor().frame(width:w-28,height:largeRectH).clipShape(RoundedRectangle(cornerRadius:largeRectRadius,style:.continuous))
        .position(x:w/2,y:14+largeRectH/2).allowsHitTesting(false)
        .opacity(playing ? 1 : 0)
        .animation(playing ? .easeOut(duration:0.2).delay(0.45) : .easeOut(duration:0.18),value:playing)
      }else{
      Image(uiImage:img).accentedFullColor().frame(width:w*1.5,height:w*1.5).clipShape(Circle())
       // Speed-only test on formal v2.0: small disc diameter is
       // 1.5w vs medium 0.92h (about 1.63x at equal widget height),
       // so at the same 12s period its edge steps about 1.63x as
       // far per frame and reads as frame drops. Owner asked both sizes slowed together:
       // medium 18s/rev, small 29s/rev (18 x 1.63 ~= 29), one step slower than speed test,
       // so both edge steps match and both are slower than formal.
       // Nothing else changes: morph, layering, layout, tap, bg.
       // v2.5 test (owner 2026-12-24): large spin regular 150s/rev, faster 120s/rev; small unchanged 58/29.
       .modifier(SpinMod(period:large ? (entry.largeSpinMode==2 ? 150 : 120) : entry.spinMode==0 ? 0 : entry.spinMode==2 ? 60 : 45))
       .overlay(Circle().stroke(fg.opacity(0.35),lineWidth:1))
       .overlay(ZStack{Circle().fill(Color.black.opacity(0.35)).frame(width:w*0.22,height:w*0.22);Circle().fill(large ? Color(red:blendRGB.0,green:blendRGB.1,blue:blendRGB.2) : Color.white).frame(width:w*0.08,height:w*0.08)}) // v2.5 test: large keeps the shadow ring around the centre, centre hole filled opaque with the disc cover base colour so no shadow falls inside the hole (owner 2026-12-24); small keeps white hole
       .position(x:w/2,y:large ? -largeLift : -w*0.16).allowsHitTesting(false)
       .opacity(playing ? 1 : 0)
       .animation(playing ? .easeOut(duration:0.2).delay(0.45) : .easeOut(duration:0.18),value:playing)
      }
      VStack(spacing:large ? 6 : 3){Spacer().allowsHitTesting(false);ScrollTitle(entry:entry,size:large ? 20 : 13,weight:.medium,color:fg,avail:w-20,centered:true).allowsHitTesting(false);Text(entry.subtitle).font(.system(size:large ? 15 : 11)).foregroundColor(subFG).lineLimit(1).truncationMode(.tail).frame(width:w-20,alignment:.center).clipped().allowsHitTesting(false);TimeRow(entry:entry,size:large ? 16 : 12,color:timeColor,playing:playing)}.frame(width:w-20).padding(.bottom,large ? 20 : 12).padding(.horizontal,10)
       .blur(radius:playing ? 0 : 8)
       .offset(y:playing ? 0 : 6)
       .opacity(playing ? 1 : 0)
       .animation(playing ? .easeOut(duration:0.4).delay(0.25) : .easeIn(duration:0.3),value:playing)
     }
    }else{
     // No cover (no artwork, or cover file unreadable): still show
     // song text/time. Bare note hid the title entirely (iOS 26
     // report: white widget, note only, tap opens Coda).
     if medium{
      HStack(spacing:14){Image(systemName:"music.note").font(.system(size:40)).foregroundColor(.gray).frame(width:h*0.92,height:h*0.92).layoutPriority(1).allowsHitTesting(false);VStack(alignment:.leading,spacing:5){ScrollTitle(entry:entry,size:17,weight:.semibold,color:fg,avail:max(80,w-14-h*0.92-14-14),centered:false).allowsHitTesting(false);Text(entry.subtitle).font(.system(size:13)).foregroundColor(subFG).lineLimit(1).truncationMode(.tail).frame(width:max(80,w-14-h*0.92-14-14),alignment:.leading).clipped().allowsHitTesting(false);TimeRow(entry:entry,size:13,color:timeColor,playing:playing,leadingGlyph:true,rowWidth:max(80,w-14-h*0.92-14-14))}.frame(width:max(80,w-14-h*0.92-14-14),alignment:.leading)}.padding(.horizontal,14).frame(width:w,height:h)
     }else{
      VStack(spacing:large ? 8 : 4){Image(systemName:"music.note").font(.system(size:large ? 56 : 36)).foregroundColor(.gray).allowsHitTesting(false);Text(entry.displayTitle).font(.system(size:large ? 20 : 13,weight:.medium)).foregroundColor(fg).lineLimit(1).allowsHitTesting(false);Text(entry.subtitle).font(.system(size:large ? 15 : 11)).foregroundColor(subFG).lineLimit(1).allowsHitTesting(false);TimeRow(entry:entry,size:large ? 16 : 12,color:timeColor,playing:playing)}.padding(.horizontal,10).frame(width:w,height:h)
     }
    }
    if !playing && entry.cover != nil{
     // Issue #71 / #73: When paused, keep the full-bleed cover artwork while surfacing a
     // crisp translucent bottom control overlay (track title + prev / play / next) so users
     // can resume or skip directly instead of facing a bare cover image with no controls.
     // Tapping the upper cover opens Coda cleanly without altering playback state.
     let controlsH:CGFloat = large ? 96 : (medium ? 64 : 68)
     let coverTapH:CGFloat = max(40, h - controlsH)
     VStack(spacing:0){
      Link(destination:URL(string:"coda-widget://open")!){
       Color.black.opacity(0.001).frame(width:w,height:coverTapH).contentShape(Rectangle())
      }
      ZStack(alignment:.bottom){
       LinearGradient(
        colors:[Color.black.opacity(0),Color.black.opacity(0.56),Color.black.opacity(0.78)],
        startPoint:.top,endPoint:.bottom
       ).allowsHitTesting(false)
       if medium{
        HStack(spacing:10){
         VStack(alignment:.leading,spacing:2){
          Text(entry.title).font(.system(size:14,weight:.semibold)).foregroundColor(.white).lineLimit(1)
          if !entry.subtitle.isEmpty{
           Text(entry.subtitle).font(.system(size:11,weight:.medium)).foregroundColor(.white.opacity(0.78)).lineLimit(1)
          }
         }
         .frame(maxWidth:.infinity,alignment:.leading)
         .allowsHitTesting(false)
         HStack(spacing:8){
          widgetPrevTrackControl{
           Image(systemName:"backward.fill").font(.system(size:13,weight:.semibold)).foregroundColor(.white)
            .frame(width:32,height:32).background(Color.white.opacity(0.18),in:Circle()).contentShape(Circle())
          }
          widgetTogglePlayControl(playing:false,tapLink:entry.tapLink){
           Image(systemName:"play.fill").font(.system(size:15,weight:.bold)).foregroundColor(.black)
            .frame(width:36,height:36).background(Color.white.opacity(0.94),in:Circle()).contentShape(Circle())
          }
          widgetNextTrackControl{
           Image(systemName:"forward.fill").font(.system(size:13,weight:.semibold)).foregroundColor(.white)
            .frame(width:32,height:32).background(Color.white.opacity(0.18),in:Circle()).contentShape(Circle())
          }
         }
        }
        .padding(.horizontal,14)
        .padding(.bottom,12)
       }else{
        VStack(spacing:large ? 8 : 5){
         Text(entry.title)
          .font(.system(size:large ? 16 : 12,weight:.semibold))
          .foregroundColor(.white)
          .lineLimit(1)
          .shadow(color:.black.opacity(0.45),radius:2,y:1)
          .allowsHitTesting(false)
         HStack(spacing:large ? 18 : 10){
          widgetPrevTrackControl{
           Image(systemName:"backward.fill")
            .font(.system(size:large ? 16 : 12,weight:.semibold))
            .foregroundColor(.white)
            .frame(width:large ? 40 : 30,height:large ? 40 : 30)
            .background(Color.white.opacity(0.18),in:Circle())
            .contentShape(Circle())
          }
          widgetTogglePlayControl(playing:false,tapLink:entry.tapLink){
           Image(systemName:"play.fill")
            .font(.system(size:large ? 18 : 14,weight:.bold))
            .foregroundColor(.black)
            .frame(width:large ? 46 : 34,height:large ? 46 : 34)
            .background(Color.white.opacity(0.94),in:Circle())
            .contentShape(Circle())
          }
          widgetNextTrackControl{
           Image(systemName:"forward.fill")
            .font(.system(size:large ? 16 : 12,weight:.semibold))
            .foregroundColor(.white)
            .frame(width:large ? 40 : 30,height:large ? 40 : 30)
            .background(Color.white.opacity(0.18),in:Circle())
            .contentShape(Circle())
          }
         }
        }
        .padding(.horizontal,10)
        .padding(.bottom,large ? 14 : 10)
       }
      }
      .frame(width:w,height:controlsH)
     }
     .frame(width:w,height:h)
     .transition(.opacity)
    }
    if playing && entry.cover != nil{
     // v2.3 owner design: while playing, tapping the cover area
     // opens Coda (plain coda-widget://open, no play=1, so playback
     // state is untouched); everywhere else play/pause; the ＜ ＞
     // 44x44 frames keep priority.
     if !medium && !(large && largeRect){
      widgetTogglePlayControl(playing:true){Rectangle().fill(Color.black.opacity(0.001)).frame(width:w,height:w*0.221).contentShape(Rectangle())}.frame(width:w,height:h,alignment:.top).offset(y:openRectH)
     }
     Link(destination:URL(string:"coda-widget://open")!){Rectangle().fill(Color.black.opacity(0.001)).frame(width:medium ? 14+mediumCover : w,height:medium ? h : openRectH).contentShape(Rectangle())}.frame(width:w,height:h,alignment:medium ? .leading : .top)
    }
   }.frame(width:w,height:h).clipped()
    .unredacted().privacySensitive(false)
    .modifier(AdaptiveBG(bg:bg))
   }
  }
 }
}
// iOS 26 compat test: album artwork must stay full color in accented
// (clear/tinted) rendering; unadapted opaque images tint solid white.
extension Image{
 @ViewBuilder func accentedFullColor()->some View{
  if #available(iOS 18.0,*){self.resizable().widgetAccentedRenderingMode(.fullColor).scaledToFill()}else{self.resizable().scaledToFill()}
 }
}
var lastRenderLog=""
func logRender(family:WidgetFamily,mode:WidgetRenderingMode,redacted:RedactionReasons,entry:Entry){
 let key="\(family)|\(mode)|\(redacted.rawValue)|\(entry.playing)|\(entry.cover != nil)|\(entry.lyric)|\(entry.lyricOffset)"
 if key != lastRenderLog{ lastRenderLog=key; wlog("view render family=\(family) renderingMode=\(mode) redacted=\(redacted.rawValue) playing=\(entry.playing) cover=\(entry.cover != nil) lyricActive=\(entry.lyricActive) lyricOffset=\(entry.lyricOffset) lyric=\(entry.lyric)") }
}
struct AdaptiveBG:ViewModifier{var bg:Color
 func body(content:Content)->some View{
  if #available(iOS 17.0,*){content.containerBackground(bg,for:.widget)}else{content}
 }}
struct CodaLockScreenWidgetEntryView:View{
 var entry:Entry
 @Environment(\.widgetFamily) var family
 var body:some View{
  Group{
   switch family{
   case .accessoryInline:
    Label{
     Text("\(entry.title) · \(entry.playbackModeTitle)")
    } icon:{
     Image(systemName:entry.playing ? "waveform" : entry.playbackModeSymbol)
    }
   case .accessoryCircular:
    widgetCycleModeControl{
     ZStack{
      AccessoryWidgetBackground()
      VStack(spacing:2){
       Image(systemName:entry.playbackModeSymbol)
        .font(.system(size:16,weight:.semibold))
        .codaSymbolReplaceTransition()
       Text(entry.playbackModeTitle)
        .font(.system(size:9,weight:.semibold))
        .lineLimit(1)
        .minimumScaleFactor(0.75)
      }
     }
    }
   default:
    VStack(alignment:.leading,spacing:4){
     HStack(spacing:4){
      Image(systemName:entry.playing ? "waveform" : "music.note")
       .font(.system(size:10,weight:.bold))
      Text(entry.displayTitle)
       .font(.system(size:13,weight:.semibold))
       .lineLimit(1)
     }
     Text(entry.activePlaylistTitle.isEmpty ? entry.subtitle : "\(entry.artist) · \(entry.activePlaylistTitle)")
      .font(.system(size:11))
      .foregroundStyle(.secondary)
      .lineLimit(1)
     HStack(spacing:10){
      widgetTogglePlayControl(playing:entry.playing,tapLink:entry.tapLink){
       Image(systemName:entry.playing ? "pause.fill" : "play.fill")
        .font(.system(size:12,weight:.bold))
        .codaSymbolReplaceTransition()
        .frame(width:24,height:20)
      }
      widgetCycleModeControl{
       HStack(spacing:2){
        Image(systemName:entry.playbackModeSymbol)
         .font(.system(size:11,weight:.semibold))
         .codaSymbolReplaceTransition()
        Text(entry.playbackModeTitle)
         .font(.system(size:10,weight:.semibold))
         .lineLimit(1)
       }
      }
      widgetToggleLikeControl{
       Image(systemName:entry.liked ? "heart.fill" : "heart")
        .font(.system(size:12,weight:.semibold))
        .codaSymbolReplaceTransition()
        .frame(width:22,height:20)
      }
      Link(destination:URL(string:"coda-widget://open?action=playlists")!){
       Image(systemName:"music.note.list")
        .font(.system(size:12,weight:.semibold))
        .frame(width:22,height:20)
      }
     }
    }
    .frame(maxWidth:.infinity,alignment:.leading)
   }
  }
  .modifier(AdaptiveBG(bg:.clear))
 }
}
struct CodaWidgetEntryRouter:View{
 var entry:Entry
 @Environment(\.widgetFamily) var family
 var body:some View{
  switch family{
  case .accessoryRectangular,.accessoryCircular,.accessoryInline:
   CodaLockScreenWidgetEntryView(entry:entry)
  default:
   WidgetView(entry:entry)
  }
 }
}
struct CodaWidget:Widget{
 var body:some WidgetConfiguration{
  StaticConfiguration(kind:"CodaPlayerWidget",provider:Provider()){entry in
   CodaWidgetEntryRouter(entry:entry)
  }.configurationDisplayName("Coda").description("正在播放 · 播放模式与快捷歌单").supportedFamilies([.systemSmall,.systemMedium,.systemLarge,.systemExtraLarge,.accessoryRectangular,.accessoryCircular,.accessoryInline]).codaContentMarginsDisabled()
 }
}
#if canImport(ActivityKit)
@available(iOS 16.2, *)
struct CodaPlaybackLiveActivity: Widget {
 var body: some WidgetConfiguration {
  ActivityConfiguration(for: CodaPlaybackActivityAttributes.self) { context in
   let st = context.state
   VStack(spacing: 10) {
    HStack(spacing: 8) {
     Image(systemName: st.isPlaying ? "waveform" : "music.note")
      .font(.system(size: 13, weight: .bold))
      .foregroundStyle(.pink)
     VStack(alignment: .leading, spacing: 1) {
      Text(st.title)
       .font(.subheadline.weight(.semibold))
       .foregroundStyle(.white)
       .lineLimit(1)
      Text(st.playlistTitle.isEmpty ? st.artist : "\(st.artist) · \(st.playlistTitle)")
       .font(.caption2)
       .foregroundStyle(.white.opacity(0.72))
       .lineLimit(1)
     }
     Spacer(minLength: 6)
     widgetToggleLikeControl {
      Image(systemName: st.liked ? "heart.fill" : "heart")
       .font(.system(size: 16, weight: .semibold))
       .foregroundStyle(st.liked ? .pink : .white.opacity(0.85))
       .codaSymbolReplaceTransition()
       .frame(width: 30, height: 30)
     }
    }

    if st.duration > 0 {
     if st.isPlaying {
      let start = st.updatedAt.addingTimeInterval(-max(0, min(st.elapsed, st.duration)))
      let end = start.addingTimeInterval(st.duration)
      ProgressView(timerInterval: start...end, countsDown: false) {
       EmptyView()
      } currentValueLabel: {
       EmptyView()
      }
      .tint(.white)
      .frame(height: 4)
     } else {
      ProgressView(value: min(max(0, st.elapsed), st.duration), total: st.duration)
       .tint(.white.opacity(0.7))
       .frame(height: 4)
     }
    }

    HStack(spacing: 0) {
     widgetCyclePlaylistControl {
      Image(systemName: "music.note.list")
       .font(.system(size: 16, weight: .semibold))
       .foregroundStyle(.white.opacity(0.9))
       .frame(maxWidth: .infinity, minHeight: 32)
     }

     widgetPrevTrackControl {
      Image(systemName: "backward.fill")
       .font(.system(size: 18, weight: .semibold))
       .foregroundStyle(.white)
       .frame(maxWidth: .infinity, minHeight: 32)
     }

     widgetTogglePlayControl(playing: st.isPlaying) {
      Image(systemName: st.isPlaying ? "pause.fill" : "play.fill")
       .font(.system(size: 21, weight: .bold))
       .foregroundStyle(.white)
       .codaSymbolReplaceTransition()
       .frame(maxWidth: .infinity, minHeight: 32)
     }

     widgetNextTrackControl {
      Image(systemName: "forward.fill")
       .font(.system(size: 18, weight: .semibold))
       .foregroundStyle(.white)
       .frame(maxWidth: .infinity, minHeight: 32)
     }

     widgetCycleModeControl {
      Image(systemName: st.playbackModeSymbol)
       .font(.system(size: 16, weight: .semibold))
       .foregroundStyle(st.playbackModeRaw == "sequential" ? .white.opacity(0.78) : .pink)
       .codaSymbolReplaceTransition()
       .frame(maxWidth: .infinity, minHeight: 32)
     }
    }
   }
   .padding(.horizontal, 16)
   .padding(.vertical, 12)
   .activityBackgroundTint(Color.black.opacity(0.84))
   .activitySystemActionForegroundColor(.white)
  } dynamicIsland: { context in
   let st = context.state
   return DynamicIsland {
    DynamicIslandExpandedRegion(.leading) {
     Image(systemName: st.isPlaying ? "waveform" : "music.note")
      .font(.system(size: 15, weight: .bold))
      .foregroundStyle(.pink)
    }
    DynamicIslandExpandedRegion(.trailing) {
     widgetToggleLikeControl {
      Image(systemName: st.liked ? "heart.fill" : "heart")
       .foregroundStyle(st.liked ? .pink : .white)
       .codaSymbolReplaceTransition()
     }
    }
    DynamicIslandExpandedRegion(.center) {
     VStack(spacing: 1) {
      Text(st.title).font(.caption.weight(.semibold)).lineLimit(1)
      Text(st.artist).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
     }
    }
    DynamicIslandExpandedRegion(.bottom) {
     HStack(spacing: 18) {
      widgetCyclePlaylistControl {
       Image(systemName: "music.note.list").font(.system(size: 15, weight: .semibold))
      }
      widgetPrevTrackControl {
       Image(systemName: "backward.fill").font(.system(size: 17, weight: .semibold))
      }
      widgetTogglePlayControl(playing: st.isPlaying) {
       Image(systemName: st.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 19, weight: .bold))
        .codaSymbolReplaceTransition()
      }
      widgetNextTrackControl {
       Image(systemName: "forward.fill").font(.system(size: 17, weight: .semibold))
      }
      widgetCycleModeControl {
       Image(systemName: st.playbackModeSymbol).font(.system(size: 15, weight: .semibold))
        .foregroundStyle(st.playbackModeRaw == "sequential" ? .white : .pink)
        .codaSymbolReplaceTransition()
      }
     }
    }
   } compactLeading: {
    Image(systemName: st.isPlaying ? "waveform" : st.playbackModeSymbol)
     .font(.system(size: 12, weight: .semibold))
     .foregroundStyle(.pink)
   } compactTrailing: {
    Image(systemName: st.playbackModeSymbol)
     .font(.system(size: 12, weight: .semibold))
     .codaSymbolReplaceTransition()
   } minimal: {
    Image(systemName: st.playbackModeSymbol)
     .font(.system(size: 12, weight: .semibold))
     .foregroundStyle(.pink)
   }
  }
 }
}
#endif
@main struct CodaWidgetBundle:WidgetBundle{
 var body:some Widget{
  CodaWidget()
  #if canImport(ActivityKit)
  if #available(iOS 16.2, *) {
   CodaPlaybackLiveActivity()
  }
  #endif
 }
}
