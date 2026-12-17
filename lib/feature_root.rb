# frozen_string_literal: true

require "open3"

# Which checkout holds a feature's specs/<slug>/, the same answer for
# bin/plan-review, bin/claude-state and bin/claude-status.
#
# Before approval the feature dir lives in the main checkout. At approval
# /plan-issue moves it into the feature worktree (.claude/worktrees/<slug>), and
# CLAUDE_PROJECT_DIR keeps naming the main checkout. So, in order:
#   1. the current directory or the nearest parent holding specs/<slug> (a
#      session in the worktree, or in a subdirectory of it);
#   2. CLAUDE_PROJECT_DIR (when set and not empty) if it holds it;
#   3. any worktree of the project's repository that holds it, at the same
#      path below its top level (a session started in the main checkout after
#      approval, monorepos included);
#   4. else CLAUDE_PROJECT_DIR, else the current directory.
module FeatureRoot
  module_function

  def find(slug, cwd: Dir.pwd, env: ENV["CLAUDE_PROJECT_DIR"])
    env = nil if env.to_s.empty?
    up = ancestor_with(cwd, slug)
    return up if up
    return env if env && holds?(env, slug)

    worktree_with(env || cwd, slug) || env || cwd
  end

  # Features approved before the plan moved into the worktree kept their
  # gitignored status/ (gate state, activity) in the main checkout. When the
  # resolved checkout has none and the project dir does, move it over once, so
  # the approval stays visible and later writes land beside it.
  def adopt_status(root, slug, env: ENV["CLAUDE_PROJECT_DIR"])
    return if env.to_s.empty? || File.expand_path(env) == File.expand_path(root) || !holds?(root, slug)

    from = File.join(env, "specs", slug, "status")
    to = File.join(root, "specs", slug, "status")
    return unless File.directory?(File.join(from, "state")) && !File.directory?(File.join(to, "state"))

    require "fileutils"
    FileUtils.mkdir_p(to)
    Dir.children(from).each do |name|
      src = File.join(from, name)
      dst = File.join(to, name)
      if name == "activity.jsonl" && File.exist?(dst)
        # The hook may already have started a log here: keep the older history
        # first, then what was logged since.
        File.write(dst, File.read(src) + File.read(dst))
        FileUtils.rm_f(src)
      elsif File.exist?(dst)
        FileUtils.rm_rf(src) # regenerated output (status.json/html); the new one wins
      else
        FileUtils.mv(src, dst)
      end
    end
    FileUtils.rm_rf(from)
  rescue SystemCallError
    nil
  end

  def holds?(dir, slug)
    File.directory?(File.join(dir, "specs", slug))
  end

  def ancestor_with(dir, slug)
    dir = File.expand_path(dir)
    loop do
      return dir if holds?(dir, slug)

      parent = File.dirname(dir)
      return nil if parent == dir

      dir = parent
    end
  end

  def worktree_with(project, slug)
    prefix, ok = git(project, "rev-parse", "--show-prefix")
    return nil unless ok

    list, ok = git(project, "worktree", "list", "--porcelain")
    return nil unless ok

    list.each_line.map { |l| l[/\Aworktree (.+)\n?\z/, 1] }.compact.each do |top|
      dir = File.join(top, prefix.strip).chomp("/")
      return dir if holds?(dir, slug)
    end
    nil
  end

  def git(dir, *args)
    out, status = Open3.capture2("git", "-C", dir, *args, err: File::NULL)
    [out.dup.force_encoding(Encoding::UTF_8).scrub, status.success?]
  rescue SystemCallError
    ["", false]
  end
end
