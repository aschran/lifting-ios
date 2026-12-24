#if DEBUG
import WorkoutCore

extension Demo {
    /// "watch-rest" shows the Watch at the point of the phone's "rest".
    private var scene: String { String(name.dropFirst("watch-".count)) }

    func runOnWatch() {
        switch scene {
        case "idle": gym.past()
        case "finished":
            run("all-done")
            gym.sync()
            gym.phone.finish()
        case "fix", "just-done": run("last")
        default: run(scene)
        }
        gym.sync()
    }

    func show(_ host: WatchHost) {
        if scene == "fix" { host.openFix() }
    }
}
#endif
