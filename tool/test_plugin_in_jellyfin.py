#!/usr/bin/env python3
"""Has an administrator of a new Jellyfin server install the plugin, update it and take it off again.

Usage: test_plugin_in_jellyfin.py [version of Jellyfin]
Without a version it does so with each one that the plugin is meant for, one after the other. The servers run in containers
and are gone afterwards. The web app in it is the small one of the tests in C#, because only what the plugin does counts here.
"""
import hashlib, http.client, json, os, pathlib, re, secrets, shutil, subprocess, sys, tempfile, time

sys.dont_write_bytecode = True  # Keeps the source folder clean.
ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.append(str(ROOT / "tool/test_server"))
import library

SERVERS = ["10.11", "12.4"]
WEB = ROOT / "plugin/Everyfin.Tests/web"
MAIN = "main.3f2a9c41d07be5a8.js"
NEWER_MAIN = "main.d07be5a83f2a9c41.js"
TYPES = {".html": "text/html", ".js": "text/javascript", ".mjs": "text/javascript", ".wasm": "application/wasm"}
FOR_EVER = "public, max-age=31536000, immutable"


def build(web, version, folder):
    environment = os.environ | {"WEB": str(web), "PLUGIN_VERSION": version, "PLUGIN_BUILD": str(folder)}
    subprocess.run([ROOT / "tool/build_plugin.sh"], env=environment, check=True, stdout=subprocess.DEVNULL)
    # The addresses of the release, which is not there, become some of the server itself, which hands out what lies beside its page.
    catalogue = folder / "manifest.json"
    shutil.copy(ROOT / "plugin/package/everyfin.png", folder)
    catalogue.write_text(re.sub(r'"https://[^"]*/([^"/]+)"', r'"http://127.0.0.1:8096/web/catalogue/\1"', catalogue.read_text()))


class Jellyfin:
    def __init__(self, version, folder):
        self.version, self.name, self.config, self.catalogue = version, f"everyfin-plugin-test-{version}-{os.getpid()}", folder / "config", folder / "catalogue"
        self.config.mkdir()
        self.catalogue.mkdir()
        self.base = ""
        self.server = library.Server(None)

    def start(self):
        subprocess.run(["docker", "run", "-d", "--name", self.name, "--user", str(os.getuid()), "-p", "127.0.0.1::8096", "-v", f"{self.config}:/config",
                        "-v", f"{self.catalogue}:/jellyfin/jellyfin-web/catalogue:ro", f"jellyfin/jellyfin:{self.version}"], check=True, stdout=subprocess.DEVNULL)
        library.sign_in(self.server, self.find(), secrets.token_urlsafe(9))

    def find(self):
        """Docker gives it another address at each start."""
        self.address = subprocess.check_output(["docker", "port", self.name, "8096"], text=True).strip()
        self.server.url = f"http://{self.address}{self.base}"
        return self.server.wait_until_ready()

    def call(self, *arguments, **query):
        return self.server.call(*arguments, **query)

    def offer(self, folder):
        shutil.copytree(folder, self.catalogue, dirs_exist_ok=True)

    def log(self):
        return subprocess.run(["docker", "logs", self.name], check=True, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT).stdout

    def restart(self):
        self.start_again(lambda: self.call("POST", "/System/Restart"))

    def move_to(self, base):
        """Into a folder of its address. Jellyfin answers nowhere until it starts again, so it cannot be asked to."""
        self.call("POST", "/System/Configuration/network", self.call("GET", "/System/Configuration/network") | {"BaseUrl": base})
        self.base = base
        self.start_again(lambda: subprocess.run(["docker", "restart", self.name], check=True, stdout=subprocess.DEVNULL))

    def start_again(self, order):
        starts = self.log().count("Startup complete")
        order()
        wait_until(lambda: self.log().count("Startup complete") > starts, "Jellyfin starts again")
        self.find()

    def ask(self, path, method="GET", **headers):
        """Status, headers and content of an address below the server's own, just as they come."""
        connection = http.client.HTTPConnection(self.address, timeout=60)
        connection.request(method, f"{self.base}/{path}", headers={name.replace("_", "-"): value for name, value in headers.items()})
        with connection.getresponse() as answer:
            return answer.status, answer.headers, answer.read()

    def installed(self):
        return [(plugin["Version"], plugin["Status"]) for plugin in self.call("GET", "/Plugins") if plugin["Name"] == "Everyfin"]

    def folders(self):
        return sorted(path.name for path in self.config.rglob("*") if "everyfin" in path.name.lower() and path.suffix not in (".dll", ".png"))


def wait_until(is_so, what):
    for _ in range(240):
        if is_so():
            return
        time.sleep(0.5)
    sys.exit(f"Waited two minutes for this: {what}")


def expect(what, found, expected):
    if found != expected:
        raise AssertionError(f"{what}: expected {expected!r}, found {found!r}")


def check_page(jellyfin, web, version):
    """Everybody gets the folder "web", and an administrator the entry in the menu."""
    status, headers, _ = jellyfin.ask("everyfin")
    expect("the address without a slash", (status, headers["Location"]), (302, "everyfin/"))
    expect("the first page", jellyfin.ask("everyfin/")[2], (web / "index.html").read_bytes())
    for file in sorted(web.iterdir()):
        name, kind = file.name, TYPES.get(file.suffix)
        if not kind:
            continue
        plain = file.read_bytes()
        cached = "no-cache" if name == "index.html" else FOR_EVER
        status, headers, content = jellyfin.ask(f"everyfin/{name}")
        expect(name, (status, headers["Content-Type"], headers["Cache-Control"], headers["Content-Encoding"], content), (200, kind, cached, None, plain))
        status, headers, content = jellyfin.ask(f"everyfin/{name}", "HEAD")
        expect(f"HEAD {name}", (status, headers["Content-Length"], content), (200, str(len(plain)), b""))
        status, headers, content = jellyfin.ask(f"everyfin/{name}", Range="bytes=2-4")
        expect(f"a part of {name}", (status, content), (206, plain[2:5]))
        for encoding, ending in {"br": ".br", "gzip": ".gz"}.items():
            packed = web / f"{name}{ending}"
            if packed.exists():
                status, headers, content = jellyfin.ask(f"everyfin/{name}", Accept_Encoding=encoding)
                expect(f"{name}{ending}", (status, headers["Content-Encoding"], headers["Vary"], content), (200, encoding, "Accept-Encoding", packed.read_bytes()))
    status, headers, _ = jellyfin.ask("everyfin/")
    expect("the policy", headers["Content-Security-Policy"].split(";")[0], "default-src 'self'")
    status, again, content = jellyfin.ask("everyfin/", If_None_Match=headers["ETag"])
    expect("a page that is known", (status, content), (304, b""))
    for path in ("everyfin/nothing.js", "everyfin/.build_id", "everyfin/%2e%2e/meta.json", "everyfin/..%2fmeta.json", "everyfin/..%5cmeta.json"):
        expect(path, jellyfin.ask(path)[0], 404)

    pages = jellyfin.call("GET", "/web/ConfigurationPages", enableInMainMenu="true")
    expect("the menu", [page["DisplayName"] for page in pages if page["Name"] == "Everyfin"], ["Everyfin"])
    expect("the version on the page", f"Version {version}<".encode() in jellyfin.ask("web/ConfigurationPage?name=Everyfin")[2], True)
    (plugin,) = [plugin for plugin in jellyfin.call("GET", "/Plugins") if plugin["Name"] == "Everyfin"]
    status, _, picture = jellyfin.ask(f"Plugins/{plugin['Id']}/{plugin['Version']}/Image")
    expect("the picture", (status, picture), (200, (ROOT / "plugin/package/everyfin.png").read_bytes()))
    return headers["ETag"]


def try_with(server, folder, older, newer):
    folder.mkdir()
    jellyfin = Jellyfin(server, folder)
    try:
        jellyfin.start()
        expect("a server without the plugin", jellyfin.ask("everyfin/")[0], 404)

        jellyfin.offer(older["folder"])
        jellyfin.call("POST", "/Repositories", [*jellyfin.call("GET", "/Repositories"), {"Name": "Everyfin", "Url": "http://127.0.0.1:8096/web/catalogue/manifest.json", "Enabled": True}])
        (package,) = [package for package in jellyfin.call("GET", "/Packages") if package["name"] == "Everyfin"]
        jellyfin.call("POST", "/Packages/Installed/Everyfin", assemblyGuid=package["guid"], version=package["versions"][0]["version"])
        jellyfin.restart()
        expect("the plugins", jellyfin.installed(), [(older["version"], "Active")])
        tag = check_page(jellyfin, older["web"], older["version"].removesuffix(".0"))
        print(f"ok   {server}: installed")

        jellyfin.offer(newer["folder"])
        jellyfin.server.run_tasks("PluginUpdates")
        jellyfin.restart()
        expect("the plugins", jellyfin.installed(), [(newer["version"], "Active")])
        expect("the folders", jellyfin.folders(), [f"Everyfin_{newer['version']}"])
        expect("a page from before the update", jellyfin.ask("everyfin/", If_None_Match=tag)[0], 200)
        expect("a file from before the update", jellyfin.ask(f"everyfin/{MAIN}")[0], 404)
        check_page(jellyfin, newer["web"], newer["version"])
        print(f"ok   {server}: updated")

        jellyfin.move_to("/films")
        check_page(jellyfin, newer["web"], newer["version"])
        print(f"ok   {server}: in a folder of the address, as behind many a proxy")

        # Jellyfin cannot delete the files now, and does so when it starts again.
        (web,) = jellyfin.config.rglob(f"Everyfin_{newer['version']}/web")
        for held in (web.parent, web):
            held.chmod(0o500)
        jellyfin.call("DELETE", f"/Plugins/{package['guid']}/{newer['version']}")
        expect("the files, before the restart", (web / "index.html").exists(), True)
        expect("a plugin that was taken off, before the restart", jellyfin.ask("everyfin/")[0], 404)
        for held in (web.parent, web):
            held.chmod(0o700)
        jellyfin.restart()
        expect("the plugins", (jellyfin.installed(), jellyfin.folders()), ([], []))
        expect("a server without the plugin", jellyfin.ask("everyfin/")[0], 404)
        expect("what Jellyfin complained about", [line.split(": ", 1)[1] for line in jellyfin.log().splitlines() if re.search(r"\[(ERR|FTL|WRN)\]", line) and "everyfin" in line.lower()],
               [f"Unable to delete /config/plugins/Everyfin_{newer['version']}, so marking as deleteOnStartup."])
        print(f"ok   {server}: removed, and nothing left behind")
    except BaseException:
        print("\n".join(jellyfin.log().splitlines()[-40:]), file=sys.stderr)
        raise
    finally:
        subprocess.run(["docker", "rm", "-fv", jellyfin.name], stdout=subprocess.DEVNULL)


if __name__ == "__main__":
    toolchain = ROOT / ".toolchain"
    toolchain.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=toolchain, prefix="plugin-test-") as folder:
        folder = pathlib.Path(folder)
        web = folder / "web"
        shutil.copytree(WEB, web)
        (web / "index.html").write_text((WEB / "index.html").read_text().replace(MAIN, NEWER_MAIN))
        for file in web.glob(f"{MAIN}*"):
            file.rename(web / file.name.replace(MAIN, NEWER_MAIN))
        older = {"version": "0.1.0.0", "folder": folder / "older", "web": WEB}
        newer = {"version": "0.1.0.1", "folder": folder / "newer", "web": web}
        build(older["web"], "0.1.0", older["folder"])
        # Whatever else lies where the package lands stays there, also the web app that goes into it.
        shutil.copytree(older["web"], folder / "again/web")
        build(folder / "again/web", "0.1.0", folder / "again")
        first, second = [hashlib.sha256((built / "everyfin-0.1.0-jellyfin.zip").read_bytes()).hexdigest() for built in (older["folder"], folder / "again")]
        expect("the package, built a second time", second, first)
        expect("what lies beside the package", sorted(path.name for path in (folder / "again").iterdir()), ["everyfin-0.1.0-jellyfin.zip", "everyfin.png", "manifest.json", "web"])
        build(newer["web"], "0.1.0.1", newer["folder"])
        for server in sys.argv[1:] or SERVERS:
            try_with(server, folder / server, older, newer)
