cask "inkrail" do
  version "0.2.0"
  sha256 "1804ca157ff1e8081aa805d7db456847db523509a713cd28faf53f9ee24bad8d"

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
