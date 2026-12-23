class Quackline < Formula
  desc "Shows your GitHub Actions queue in a small Mac window, with a duck on top"
  homepage "https://github.com/Lethrinus/quackline"
  url "https://github.com/Lethrinus/quackline/archive/refs/tags/v0.2.1.tar.gz"
  sha256 "7361eecada8c2dc6512250765e3f0c15245fd161a27a967929bd2fc7c2c54cf2"
  license "MIT"

  depends_on "gh"
  depends_on macos: :sonoma

  def install
    ENV["NATIVE"] = "1"
    system "scripts/build-app.sh", "--disable-sandbox"
    prefix.install "build/Quackline.app"
    (bin/"quackline").write <<~SH
      #!/bin/sh
      [ $# -gt 0 ] && exec "#{opt_prefix}/Quackline.app/Contents/MacOS/Quackline" "$@"
      exec open "#{opt_prefix}/Quackline.app"
    SH
  end

  service do
    run opt_prefix/"Quackline.app/Contents/MacOS/Quackline"
  end

  def caveats
    <<~EOS
      Open it with `quackline`. If you have not used GitHub's command line tool
      before, sign in first with `gh auth login`.
    EOS
  end

  test do
    plist = prefix/"Quackline.app/Contents/Info.plist"
    assert_equal version.to_s, shell_output("plutil -extract CFBundleShortVersionString raw #{plist}").strip
    assert_path_exists prefix/"Quackline.app/Contents/Resources/Quackline.icns"
  end
end
