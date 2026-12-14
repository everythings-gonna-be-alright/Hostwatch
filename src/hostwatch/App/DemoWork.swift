#if DEMO
import Foundation

/// Made-up Docker work for Pattern Composer's demo: signed programs talking to named servers, so its list has patterns
/// it may approve. Node's alone would all be left for you, as an interpreter's must.
enum DemoWork {
    static func lines(now: Date = Date()) -> [Data] {
        let app = "/Applications/Docker.app/Contents", desktop = app + "/MacOS/Docker Desktop.app/Contents/MacOS/Docker Desktop",
            backend = app + "/MacOS/com.docker.backend", docker = app + "/Resources/bin/docker", build = app + "/MacOS/com.docker.build"
        var out: [[String: Any]] = []
        func exec(_ pid: Int, _ ppid: Int, _ path: String, _ args: String, parent: String, at ago: TimeInterval) {
            out.append(["kind": "exec", "pid": pid, "ppid": ppid, "name": (path as NSString).lastPathComponent, "proc": path, "target": path,
                        "extra": "", "parent": parent, "args": args, "pstart": (now.timeIntervalSince1970 - ago).rounded(), "ago": ago])
        }
        func net(_ pid: Int, _ path: String, _ target: String, host: String, at ago: TimeInterval) {
            out.append(["kind": "net", "pid": pid, "ppid": 1, "name": (path as NSString).lastPathComponent, "proc": path, "target": target,
                        "extra": "TCP", "parent": "", "host": host, "host_src": "dns", "ago": ago])
        }
        exec(5100, 1, backend, "com.docker.backend services", parent: desktop, at: 3000)
        exec(5120, 3306, docker, "docker compose up -d", parent: "/bin/zsh", at: 1800)
        exec(5121, 3306, docker, "docker ps", parent: "/bin/zsh", at: 900)
        exec(5130, 5100, build, "com.docker.build", parent: backend, at: 1790)
        for ago in stride(from: 2900.0, through: 300, by: 260) {
            net(5100, backend, "44.208.254.194:443", host: "registry-1.docker.io", at: ago)
            net(5100, backend, "104.16.98.215:443", host: "production.cloudflare.docker.com", at: ago - 5)
        }
        net(5100, backend, "18.214.0.10:443", host: "auth.docker.io", at: 1795)
        net(5100, backend, "3.94.66.140:443", host: "desktop.docker.com", at: 2950)
        let f = DateFormatter(), iso = ISO8601DateFormatter()
        f.dateFormat = "HH:mm:ss"
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return out.sorted { ($0["ago"] as! Double) > ($1["ago"] as! Double) }.compactMap { obj in
            var o = obj
            let date = now.addingTimeInterval(-(o.removeValue(forKey: "ago") as! Double))
            (o["time"], o["ts"]) = (f.string(from: date), iso.string(from: date))
            return (try? JSONSerialization.data(withJSONObject: o)).map { $0 + Data("\n".utf8) }
        }
    }
}
#endif
