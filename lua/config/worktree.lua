-- git worktree の切り替え（fzf-lua）
--   <leader>gw  : worktree を選んで現在のタブをそこへ移す（同じファイルがあれば開き直す）
--   ピッカー内で ctrl-t : 新しいタブで開く（元の worktree はそのタブに残る）
local M = {}

local function git_root(dir)
  local out = vim.fn.systemlist({ "git", "-C", dir, "rev-parse", "--show-toplevel" })
  if vim.v.shell_error ~= 0 then
    return nil
  end
  return out[1]
end

-- 現在のバッファのディレクトリ（無名バッファなどは cwd）
local function current_dir()
  local name = vim.api.nvim_buf_get_name(0)
  if name ~= "" and vim.bo.buftype == "" then
    return vim.fn.fnamemodify(name, ":p:h")
  end
  return vim.fn.getcwd()
end

local function list_worktrees(dir)
  local lines = vim.fn.systemlist({ "git", "-C", dir, "worktree", "list", "--porcelain" })
  if vim.v.shell_error ~= 0 then
    return {}
  end
  local items, cur = {}, nil
  for _, line in ipairs(lines) do
    local path = line:match("^worktree (.+)$")
    if path then
      cur = { path = path, branch = "(detached)" }
      table.insert(items, cur)
    elseif cur then
      local branch = line:match("^branch refs/heads/(.+)$")
      if branch then
        cur.branch = branch
      elseif line == "bare" then
        cur.branch = "(bare)"
      end
    end
  end
  return items
end

-- 今のファイルの worktree 内の相対パス
local function relative_file(root)
  local name = vim.api.nvim_buf_get_name(0)
  if name == "" or vim.bo.buftype ~= "" or not root then
    return nil
  end
  local full = vim.fn.fnamemodify(name, ":p")
  if full:sub(1, #root + 1) == root .. "/" then
    return full:sub(#root + 2)
  end
  return nil
end

local function switch(path, rel, new_tab)
  if new_tab then
    vim.cmd("tabnew")
  end
  vim.cmd("tcd " .. vim.fn.fnameescape(path))
  local target = rel and (path .. "/" .. rel) or nil
  if target and vim.uv.fs_stat(target) then
    vim.cmd("edit " .. vim.fn.fnameescape(target))
  elseif new_tab then
    -- ファイルが無い worktree ではファイル検索から始める
    require("fzf-lua").files({ cwd = path })
  end
  vim.notify("worktree: " .. path)
end

function M.pick()
  local dir = current_dir()
  local root = git_root(dir)
  if not root then
    vim.notify("git リポジトリではありません", vim.log.levels.WARN)
    return
  end
  local rel = relative_file(root)

  local entries = {}
  for _, wt in ipairs(list_worktrees(dir)) do
    local mark = wt.path == root and "*" or " "
    -- 表示: マーク ブランチ <TAB> パス
    table.insert(entries, string.format("%s %s\t%s", mark, wt.branch, wt.path))
  end

  local function path_of(selected)
    return selected[1] and selected[1]:match("\t(.+)$")
  end

  require("fzf-lua").fzf_exec(entries, {
    prompt = "Worktrees> ",
    fzf_opts = { ["--delimiter"] = "\t", ["--nth"] = "1" },
    preview = "git -C {2} -c color.ui=always log --oneline --decorate -20 && echo && git -C {2} -c color.ui=always status --short",
    actions = {
      ["default"] = function(selected)
        local p = path_of(selected)
        if p then
          switch(p, rel, false)
        end
      end,
      ["ctrl-t"] = function(selected)
        local p = path_of(selected)
        if p then
          switch(p, rel, true)
        end
      end,
    },
  })
end

vim.keymap.set("n", "<leader>gw", M.pick, { desc = "Switch git worktree" })
vim.api.nvim_create_user_command("Worktree", M.pick, {})

return M
