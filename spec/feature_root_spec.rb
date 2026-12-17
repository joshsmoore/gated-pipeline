# frozen_string_literal: true

require "rspec"
require "tmpdir"
require "fileutils"
require_relative "../lib/feature_root"

# Which checkout holds specs/<slug>/: before approval the main checkout, after
# approval only the feature worktree, while CLAUDE_PROJECT_DIR names main.
RSpec.describe FeatureRoot do
  let(:main) { File.realpath(Dir.mktmpdir) }
  let(:wt) { File.join(File.realpath(Dir.mktmpdir), "wt") }
  let(:slug) { "042-export" }

  def git(dir, *args)
    system("git", "-C", dir, *args, out: File::NULL, err: File::NULL) || raise("git #{args.join(' ')} failed")
  end

  before do
    git(main, "init", "-q", "-b", "main")
    git(main, "config", "user.email", "t@example.com")
    git(main, "config", "user.name", "t")
    FileUtils.mkdir_p(File.join(main, "web", "specs", "001-old"))
    File.write(File.join(main, "web", "specs", "001-old", "plan.md"), "x\n")
    git(main, "add", "-A")
    git(main, "commit", "-q", "-m", "base")
    git(main, "worktree", "add", "-q", "-b", "feature/#{slug}", wt)
    FileUtils.mkdir_p(File.join(wt, "web", "specs", slug))
  end

  it "finds the feature from a directory below the worktree's project dir" do
    sub = File.join(wt, "web", "app", "models")
    FileUtils.mkdir_p(sub)
    expect(described_class.find(slug, cwd: sub, env: File.join(main, "web"))).to eq(File.join(wt, "web"))
  end

  it "finds the feature in a worktree from the main checkout after approval" do
    expect(described_class.find(slug, cwd: File.join(main, "web"), env: File.join(main, "web")))
      .to eq(File.join(wt, "web"))
  end

  it "prefers the project dir when it holds the feature" do
    FileUtils.mkdir_p(File.join(main, "web", "specs", slug))
    expect(described_class.find(slug, cwd: "/", env: File.join(main, "web"))).to eq(File.join(main, "web"))
  end

  it "falls back to the project dir, then the current directory" do
    expect(described_class.find("999-none", cwd: main, env: File.join(main, "web"))).to eq(File.join(main, "web"))
    expect(described_class.find("999-none", cwd: main, env: "")).to eq(main)
  end
end
