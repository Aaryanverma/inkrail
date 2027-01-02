cask "inkrail" do
  version "0.3.0"
  sha256 "ef8298bb204351354e385d15eea38fdae7faeec5c5c66f4464621b66de19ab11"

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
