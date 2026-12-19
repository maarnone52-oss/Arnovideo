import WebKit
let U=URL(string:ProcessInfo.processInfo.environment["PAGINA"] ?? "http://localhost:8123/index.html?n=iphone")!
func vetro(_ f:CGRect)->WKWebView{let c=WKWebViewConfiguration();c.mediaTypesRequiringUserActionForPlayback=[]
#if os(iOS)
 c.allowsInlineMediaPlayback=true
#endif
 let w=WKWebView(frame:f,configuration:c);w.load(URLRequest(url:U));return w}
#if os(iOS)
import UIKit
@main class A:UIResponder,UIApplicationDelegate{var window:UIWindow?
 func application(_ a:UIApplication,didFinishLaunchingWithOptions o:[UIApplication.LaunchOptionsKey:Any]?)->Bool{let w=UIWindow(frame:UIScreen.main.bounds),v=UIViewController();v.view=vetro(w.bounds);w.rootViewController=v;w.makeKeyAndVisible();window=w;return true}}
#endif
