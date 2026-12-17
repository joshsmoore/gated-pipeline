# frozen_string_literal: true

require "rspec"
require "tmpdir"
require "json"

# bin/claude-state is the writer half of the status pipeline: each gate states
# what happened as JSON, so bin/claude-status never has to infer it from prose.
load File.expand_path("../bin/claude-state", __dir__)

RSpec.describe ClaudeState do
  describe ".coerce" do
    it "reads an integer as an integer" do
      expect(described_class.coerce("5")).to eq(5)
    end

    it "reads true as a boolean" do
      expect(described_class.coerce("true")).to be(true)
    end

    it "reads null as nil" do
      expect(described_class.coerce("null")).to be_nil
    end

    it "leaves anything else a string" do
      expect(described_class.coerce("HEAVY")).to eq("HEAVY")
    end
  end

  describe ".assign" do
    it "creates intermediate objects for a dotted path" do
      expect(described_class.assign({}, "adversary.blockers", 3)).to eq("adversary" => { "blockers" => 3 })
    end

    it "preserves sibling keys" do
      doc = { "adversary" => { "concerns" => 8 } }
      expect(described_class.assign(doc, "adversary.blockers", 3)["adversary"]).to include("concerns" => 8)
    end
  end

  describe ".deep_merge" do
    it "merges nested objects rather than replacing them" do
      merged = described_class.deep_merge({ "a" => { "x" => 1 } }, { "a" => { "y" => 2 } })
      expect(merged).to eq("a" => { "x" => 1, "y" => 2 })
    end
  end

  describe ".root_for" do
    it "prefers the current directory when it holds the feature (the feature worktree)" do
      wt = Dir.mktmpdir
      FileUtils.mkdir_p(File.join(wt, "specs", "099-example"))
      ENV["CLAUDE_PROJECT_DIR"] = Dir.mktmpdir
      Dir.chdir(wt) { expect(File.realpath(described_class.root_for("099-example"))).to eq(File.realpath(wt)) }
    ensure
      ENV.delete("CLAUDE_PROJECT_DIR")
    end

    it "falls back to the project dir" do
      ENV["CLAUDE_PROJECT_DIR"] = "/somewhere"
      Dir.chdir(Dir.mktmpdir) { expect(described_class.root_for("099-example")).to eq("/somewhere") }
    ensure
      ENV.delete("CLAUDE_PROJECT_DIR")
    end
  end

  describe ".run from a feature worktree" do
    let(:main) { Dir.mktmpdir }
    let(:wt) { Dir.mktmpdir }
    let(:slug) { "099-example" }

    def state(dir, gate)
      JSON.parse(File.read(File.join(dir, "specs", slug, "status", "state", "#{gate}.json")))
    end

    before do
      FileUtils.mkdir_p(File.join(main, "specs", slug, "status", "state"))
      File.write(File.join(main, "specs", slug, "status", "state", "plan.json"), JSON.generate("lane" => "SKELETON"))
      File.write(File.join(main, "specs", slug, "status", "state", "skeleton.json"), JSON.generate("x" => 1))
      FileUtils.mkdir_p(File.join(wt, "specs", slug))
      ENV["CLAUDE_PROJECT_DIR"] = main
    end

    after { ENV.delete("CLAUDE_PROJECT_DIR") }

    it "keeps the plan gate whole in both checkouts" do
      Dir.chdir(wt) do
        expect { described_class.run(["--slug", slug, "--gate", "plan", "--set", "approval.plan_revision=2"]) }
          .to output.to_stderr
      end
      [wt, main].each do |dir|
        expect(state(dir, "plan")).to include("lane" => "SKELETON", "approval" => { "plan_revision" => 2 })
      end
      expect(state(wt, "skeleton")).to eq("x" => 1)
    end
  end

  describe ".run" do
    subject(:exit_code) { described_class.run(argv) }

    let(:root) { Dir.mktmpdir }
    let(:slug) { "099-example" }
    let(:written) { JSON.parse(File.read(File.join(root, "specs", slug, "status", "state", "plan.json"))) }

    before do
      FileUtils.mkdir_p(File.join(root, "specs", slug))
      ENV["CLAUDE_PROJECT_DIR"] = root
    end

    after { ENV.delete("CLAUDE_PROJECT_DIR") }

    context "with a valid gate and sets" do
      let(:argv) { ["--slug", slug, "--gate", "plan", "--set", "lane=HEAVY", "--set", "adversary.blockers=5"] }

      it "exits zero" do
        expect(exit_code).to eq(0)
      end

      it "writes the stated lane" do
        exit_code
        expect(written["lane"]).to eq("HEAVY")
      end

      it "writes nested counts as numbers, not strings" do
        exit_code
        expect(written.dig("adversary", "blockers")).to eq(5)
      end

      it "stamps the gate identity" do
        exit_code
        expect(written).to include("schema" => described_class::SCHEMA, "slug" => slug, "gate" => "plan")
      end
    end

    context "when a later call adds a field" do
      let(:argv) { ["--slug", slug, "--gate", "plan", "--set", "approval.recorded=true"] }

      before { described_class.run(["--slug", slug, "--gate", "plan", "--set", "lane=HEAVY"]) }

      it "keeps the earlier statement" do
        exit_code
        expect(written["lane"]).to eq("HEAVY")
      end

      it "adds the new one" do
        exit_code
        expect(written.dig("approval", "recorded")).to be(true)
      end
    end

    context "with a --json object" do
      let(:argv) { ["--slug", slug, "--gate", "plan", "--json", '{"issue":{"number":53}}'] }

      it "merges it into the document" do
        exit_code
        expect(written.dig("issue", "number")).to eq(53)
      end
    end

    context "without a slug" do
      let(:argv) { ["--gate", "plan"] }

      # The slug is never inferred: emit-telemetry.sh records what inference
      # cost — ~half of 014's events were stamped onto another worktree's feature.
      it "refuses rather than guessing" do
        expect { exit_code }.to raise_error(ArgumentError, /slug is REQUIRED/)
      end
    end

    context "with a slug that has no feature directory" do
      let(:argv) { ["--slug", "999-nope", "--gate", "plan"] }

      it "refuses" do
        expect { exit_code }.to raise_error(ArgumentError, /does not exist/)
      end
    end

    context "with an unrecognised gate" do
      let(:argv) { ["--slug", slug, "--gate", "bogus"] }

      it "refuses" do
        expect { exit_code }.to raise_error(ArgumentError, /must match plan/)
      end
    end

    context "with the skeleton-lane gates" do
      it "accepts skeleton" do
        expect(described_class.run(["--slug", slug, "--gate", "skeleton", "--set", "skipped=true"])).to eq(0)
      end

      it "accepts build" do
        expect(described_class.run(["--slug", slug, "--gate", "build", "--set", "ci=green"])).to eq(0)
      end
    end

    context "with a phase gate" do
      let(:argv) { ["--slug", slug, "--gate", "phase-2", "--set", "tasks.done=4"] }

      it "accepts it" do
        expect(exit_code).to eq(0)
      end
    end
  end
end
