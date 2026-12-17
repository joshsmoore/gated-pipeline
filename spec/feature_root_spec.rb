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

  describe ".adopt_status" do
    let(:env) { File.join(main, "web") }

    before do
      FileUtils.mkdir_p(File.join(env, "specs", slug, "status", "state"))
      File.write(File.join(env, "specs", slug, "status", "state", "plan.json"), "{}\n")
    end

    it "moves a pre-worktree feature's status into the worktree once" do
      described_class.adopt_status(File.join(wt, "web"), slug, env: env)
      expect(File.read(File.join(wt, "web", "specs", slug, "status", "state", "plan.json"))).to eq("{}\n")
      expect(File.exist?(File.join(env, "specs", slug, "status", "state"))).to be(false)
    end

    it "keeps the planning history when the hook already started a log in the worktree" do
      File.write(File.join(env, "specs", slug, "status", "activity.jsonl"), "old\n")
      FileUtils.mkdir_p(File.join(wt, "web", "specs", slug, "status"))
      File.write(File.join(wt, "web", "specs", slug, "status", "activity.jsonl"), "new\n")
      described_class.adopt_status(File.join(wt, "web"), slug, env: env)
      expect(File.read(File.join(wt, "web", "specs", slug, "status", "activity.jsonl"))).to eq("old\nnew\n")
      expect(Dir.exist?(File.join(env, "specs", slug, "status"))).to be(false)
    end

    it "leaves a worktree that already has state alone" do
      FileUtils.mkdir_p(File.join(wt, "web", "specs", slug, "status", "state"))
      described_class.adopt_status(File.join(wt, "web"), slug, env: env)
      expect(File.exist?(File.join(env, "specs", slug, "status", "state", "plan.json"))).to be(true)
    end

    it "never creates a feature dir in a checkout that doesn't hold it" do
      other = Dir.mktmpdir
      described_class.adopt_status(other, slug, env: env)
      expect(Dir.exist?(File.join(other, "specs"))).to be(false)
    end
  end

  it "falls back to the project dir, then the current directory" do
    expect(described_class.find("999-none", cwd: main, env: File.join(main, "web"))).to eq(File.join(main, "web"))
    expect(described_class.find("999-none", cwd: main, env: "")).to eq(main)
  end
end
