# frozen_string_literal: true

require "rspec"
require "tmpdir"
require "fileutils"

# bin/claude-status had no spec at all — 535 lines of regex parsing over prose,
# feeding /status, the regen hook and /wrap-up's permanent run-record.json. That
# absence is why four parsing bugs survived six consecutive features while every
# retrospective re-diagnosed them.
#
# Every example below pins a shape that actually shipped wrong. The bug each one
# covers is named, so a future edit that "simplifies" a regex has to argue with
# a real log rather than a hypothetical.
load File.expand_path("../bin/claude-status", __dir__)

RSpec.describe ClaudeStatus do
  describe ".parse_orchestration" do
    context "when the log states the lane" do
      it "reads the `**Lane chosen:** HEAVY` form" do
        # The six-feature bug: the old regex demanded the value directly after
        # the colon, but the closing `**` sits between them.
        expect(described_class.parse_orchestration("**Lane chosen:** HEAVY")[:lane]).to eq("HEAVY")
      end

      # Heading form seen in a real orchestration log.
      it "reads the em-dash heading form" do
        expect(described_class.parse_orchestration("### Lane chosen — **LIGHT**")[:lane]).to eq("LIGHT")
      end

      it "reads the skeleton lane" do
        expect(described_class.parse_orchestration("**Lane chosen:** SKELETON")[:lane]).to eq("SKELETON")
      end

      it "reads the table-row form" do
        expect(described_class.parse_orchestration("| Lane | HEAVY |")[:lane]).to eq("HEAVY")
      end

      it "does not mistake prose about a lane for a decision" do
        expect(described_class.parse_orchestration("worth an explicit heavy lane spike")[:lane]).to be_nil
      end
    end

    context "when the lane is absent" do
      subject(:parsed) { described_class.parse_orchestration("nothing here") }

      it "reports nil rather than guessing" do
        expect(parsed[:lane]).to be_nil
      end

      it "warns that the lane was unreadable" do
        expect(parsed[:warnings]).to include(a_string_matching(/lane not found/))
      end
    end

    context "when the adversary states counts numerically" do
      subject(:parsed) do
        described_class.parse_orchestration(
          "### Adversary review\n**Verdict: BLOCKERS PRESENT** — 3 blockers, 8 concerns, 5 nits"
        )
      end

      it "reads the blocker count" do
        expect(parsed[:blockers]).to eq(3)
      end

      it "reads the concern count" do
        expect(parsed[:concerns]).to eq(8)
      end
    end

    context "when findings are listed as tagged rows" do
      # The original `\bBLOCKER\b` could not match the plural the adversary
      # actually writes, so this returned a confident 0.
      subject(:parsed) do
        described_class.parse_orchestration(
          "### Adversary review\n- B1 BLOCKERS: race\n- B2 BLOCKERS: stale read\n"
        )
      end

      it "counts each tagged row" do
        expect(parsed[:blockers]).to eq(2)
      end
    end

    context "when the counts cannot be read" do
      # 024's log spells them as words ("five", "ten"). Unknown is the honest
      # answer; 0 is a lie that /wrap-up bakes into run-record.json forever.
      subject(:parsed) do
        described_class.parse_orchestration("### Adversary review\n**Verdict: BLOCKERS PRESENT — five.**")
      end

      it "reports nil rather than zero" do
        expect(parsed[:blockers]).to be_nil
      end

      it "warns that the count was unreadable" do
        expect(parsed[:warnings]).to include(a_string_matching(/blocker count not readable/))
      end
    end

    context "when approval is recorded" do
      # Form seen in a real orchestration log.
      it "accepts the `### Approved — <date>` heading with content" do
        text = "### Approved — 2026-08-31\n\nHuman approved the plan as presented.\n"
        expect(described_class.parse_orchestration(text)[:approval_recorded]).to be(true)
      end

      # Form seen in a real orchestration log.
      it "accepts an explicit `Approved by the maintainer` line" do
        expect(described_class.parse_orchestration("**Approved by the maintainer**")[:approval_recorded]).to be(true)
      end
    end

    context "when the approval section holds only its placeholder" do
      subject(:parsed) do
        described_class.parse_orchestration("### Integration branch\n\n_(recorded here on approval…)_\n")
      end

      it "does not report approval" do
        expect(parsed[:approval_recorded]).to be(false)
      end
    end
  end

  describe ".parse_tasks" do
    context "with a heading that merely starts with the word Phase" do
      # 023 finding 5: an appended `## Phase notes` section became a phantom
      # 4th phase with 0/0 tasks.
      subject(:parsed) { described_class.parse_tasks("## Phase notes\n\nsome prose\n") }

      it "does not create a phantom phase" do
        expect(parsed[:phases]).to be_empty
      end
    end

    context "with a real phase heading" do
      subject(:parsed) { described_class.parse_tasks("## Phase 3 — Wiring\n- [x] T001 — do it\n- [ ] T002 — next\n") }

      it "captures the phase number" do
        # Not `.pluck` — these specs deliberately do not load Rails, so
        # ActiveSupport's Enumerable#pluck is not defined here.
        expect(parsed[:phases].first[:num]).to eq("3")
      end

      it "captures exactly one phase" do
        expect(parsed[:phases].size).to eq(1)
      end

      it "counts completed tasks" do
        expect(parsed[:done]).to eq(1)
      end
    end

    context "with an emphasised task id" do
      subject(:parsed) { described_class.parse_tasks("## Phase 1 — X\n- [x] **T001** — done\n") }

      it "still records the task" do
        expect(parsed[:total]).to eq(1)
      end
    end
  end

  describe ".skeleton_label" do
    it "reports a skeleton not yet reviewed" do
      expect(described_class.skeleton_label(nil)).to include("not reviewed")
    end

    it "reports an approved skeleton" do
      expect(described_class.skeleton_label("approval" => { "recorded" => true })).to include("approved")
    end

    it "reports a skipped skeleton" do
      expect(described_class.skeleton_label("skipped" => true)).to include("skipped")
    end
  end

  describe ".build_label" do
    it "reports a build not yet stated" do
      expect(described_class.build_label(nil)).to include("not stated")
    end

    it "reports the PR and the review counts" do
      state = { "pr" => { "number" => 7 }, "review" => { "findings" => 10, "fixed" => 7 } }
      expect(described_class.build_label(state)).to include("PR #7", "10 finding(s), 7 fixed")
    end
  end

  describe ".read_gate_state" do
    it "reads the build gate apart from the phases" do
      Dir.mktmpdir do |base|
        FileUtils.mkdir_p(File.join(base, "status", "state"))
        File.write(File.join(base, "status", "state", "build.json"), '{"ci":"green"}')
        state = described_class.read_gate_state(base)
        expect([state[:build], state[:phases]]).to eq([{ "ci" => "green" }, {}])
      end
    end
  end

  describe ".overlay_plan_state" do
    let(:prose) do
      { lane: nil, blockers: nil, concerns: nil, approval_recorded: false,
        adversary_ran: true, warnings: ["lane not found"] }
    end

    context "when a gate has stated the facts" do
      subject(:merged) do
        described_class.overlay_plan_state(
          prose, { "lane" => "heavy", "adversary" => { "blockers" => 5 } }
        )
      end

      it "prefers the gate's lane over the unparsed prose" do
        expect(merged[:lane]).to eq("HEAVY")
      end

      it "prefers the gate's counts" do
        expect(merged[:blockers]).to eq(5)
      end

      it "records that the numbers came from state" do
        expect(merged[:source]).to eq("state")
      end

      it "drops prose warnings, which describe a source no longer relied on" do
        expect(merged[:warnings]).to be_empty
      end

      it "keeps prose values the gate did not state" do
        expect(merged[:concerns]).to be_nil
      end
    end

    context "when no gate has spoken" do
      it "marks the numbers as prose-derived" do
        expect(described_class.overlay_plan_state(prose, nil)[:source]).to eq("prose")
      end
    end
  end

  describe ".detect_slug without the fallback" do
    it "names only the feature the branch names" do
      dir = Dir.mktmpdir
      system("git", "-C", dir, "init", "-q", "-b", "feature/002-new", out: File::NULL)
      FileUtils.mkdir_p(File.join(dir, "specs", "001-old"))
      expect(described_class.detect_slug(dir, nil, fallback: false)).to be_nil
      expect(described_class.detect_slug(dir, nil)).to eq("001-old")
    end
  end

  describe ".detect_slug with approved features in worktrees" do
    it "finds the newest feature dir in a feature worktree from the main checkout" do
      main = File.realpath(Dir.mktmpdir)
      run = ->(*args) { system("git", "-C", main, *args, out: File::NULL, err: File::NULL) || raise(args.join(" ")) }
      run.call("init", "-q", "-b", "main")
      run.call("-c", "user.email=t@t", "-c", "user.name=t", "commit", "-q", "--allow-empty", "-m", "i")
      wt = File.join(File.realpath(Dir.mktmpdir), "wt")
      run.call("worktree", "add", "-q", "-b", "feature/042-x", wt)
      FileUtils.mkdir_p(File.join(main, "specs", "041-old"))
      FileUtils.touch(File.join(main, "specs", "041-old"), mtime: Time.now - 3600)
      FileUtils.mkdir_p(File.join(wt, "specs", "042-x"))
      expect(described_class.detect_slug(main, nil)).to eq("042-x")
    end
  end

  describe ".latest_plan_revision" do
    it "skips a revision whose snapshot never landed" do
      base = Dir.mktmpdir
      review = File.join(base, "plan-review")
      FileUtils.mkdir_p(File.join(review, "rev-2", "src"))
      File.write(File.join(review, "revisions.json"),
                 JSON.generate([{ "revision" => 1 }, { "revision" => 2 }, { "revision" => 3 }]))
      expect(described_class.latest_plan_revision(base)).to eq(2)
    end
  end

  describe ".revision_warning" do
    def warning(approved, latest, recorded: true)
      described_class.revision_warning({ approval_recorded: recorded, approved_revision: approved }, latest)
    end

    it "says nothing when the approved revision is the latest" do
      expect(warning(3, 3)).to be_nil
    end

    it "warns when a revision newer than the approved one exists" do
      expect(warning(2, 3)).to eq("plan rev 3 is newer than the approved rev 2: re-approve before building")
    end

    it "warns when an approval names no revision" do
      expect(warning(nil, 2)).to include("names no plan revision")
    end

    it "says nothing before approval" do
      expect(warning(nil, 2, recorded: false)).to be_nil
    end

    it "warns when the approval names a revision that was never rendered" do
      expect(warning(5, 3)).to include("approval names plan rev 5, which was never rendered")
    end

    it "reads a revision stated as a string" do
      expect(warning("2", 3)).to eq("plan rev 3 is newer than the approved rev 2: re-approve before building")
    end

    it "says nothing for a plan made before plan-review existed" do
      expect(warning(nil, nil)).to be_nil
    end
  end

  describe ".read" do
    # regen-status.sh runs this tool with output discarded and `|| true`, so an
    # encoding crash under a hook/CI shell with no `LANG` silently stopped
    # status.json regenerating — with nothing anywhere reporting it.
    context "with a UTF-8 file and a non-UTF-8 default encoding" do
      let(:path) { File.join(Dir.mktmpdir, "log.md") }

      before { File.write(path, "**Lane chosen:** HEAVY — em-dash\n") }

      it "reads the content regardless of the locale's external encoding" do
        expect(described_class.read(path)).to include("HEAVY")
      end
    end

    context "with a missing file" do
      it "returns nil" do
        expect(described_class.read("/nonexistent/path.md")).to be_nil
      end
    end
  end

  describe ".render_html" do
    context "when the adversary has not run yet" do
      let(:root) { Dir.mktmpdir }

      before do
        FileUtils.mkdir_p(File.join(root, "specs", "001-demo"))
        File.write(File.join(root, "specs", "001-demo", "orchestration-log.md"),
                   "**Issue:** #1 — Demo\n\n**Lane chosen:** SKELETON\n")
      end

      it "renders the dashboard when the blocker count is unknown" do
        data = described_class.build(root, "001-demo", false)
        expect(described_class.render_html(data)).to include("001-demo")
      end
    end

    context "when a revision newer than the approved one exists" do
      let(:root) { Dir.mktmpdir }

      before do
        base = File.join(root, "specs", "001-demo")
        FileUtils.mkdir_p(File.join(base, "status", "state"))
        %w[rev-2 rev-3].each { |r| FileUtils.mkdir_p(File.join(base, "plan-review", r, "src")) }
        File.write(File.join(base, "plan-review", "revisions.json"),
                   JSON.generate([{ "revision" => 2 }, { "revision" => 3 }]))
        File.write(File.join(base, "status", "state", "plan.json"),
                   JSON.generate("lane" => "SKELETON", "approval" => { "recorded" => true, "plan_revision" => 2 }))
      end

      it "warns on the dashboard and doesn't mark the approval done" do
        html = described_class.render_html(described_class.build(root, "001-demo", false))
        expect(html).to include("plan rev 3 is newer than the approved rev 2")
        expect(html).to match(/gate todo">\s*<span class="dot"><\/span>\s*<div><strong>Approval/)
      end
    end
  end
end
