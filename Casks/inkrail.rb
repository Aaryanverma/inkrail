cask "inkrail" do
  version "0.1.3"
  sha256 "c0262433f2617fb7919008f6cf4335878afc86bcb3312cb7da61d4cb00c679a9"

  url "https://github.com/Aaryanverma/inkrail/releases/download/v#{version}/Inkrail.zip",
      verified: "github.com/Aaryanverma/inkrail/"
  name "Inkrail"
  desc "Offline typewriter for writing and sealing letters"
  homepage "https://aaryanverma.github.io/inkrail/"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :ventura

  app "Inkrail.app"

  caveats <<~EOS
    Inkrail is not notarized. If macOS blocks the first launch, see
    https://github.com/Aaryanverma/inkrail#macos
  EOS
end
