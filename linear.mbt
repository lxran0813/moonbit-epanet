///|
/// Sparse row-indexed matrix builder for `O(N + M)` Jacobian assembly on pipe networks.
pub(all) struct SparseLinearBuilder {
  n : Int32
  rows : Array[Map[Int32, Double]]
}

///|
/// Create an empty `n x n` sparse linear system builder.
pub fn SparseLinearBuilder::new(n : Int32) -> SparseLinearBuilder {
  let rows : Array[Map[Int32, Double]] = []
  for _ in 0..<n {
    rows.push(Map([]))
  }
  { n, rows, }
}

///|
/// Add `val` to sparse entry `(row, col)`.
pub fn SparseLinearBuilder::add(
  self : SparseLinearBuilder,
  row : Int32,
  col : Int32,
  val : Double,
) -> Unit {
  if val == 0.0 {
    return
  }
  let r = self.rows[row]
  match r.get(col) {
    Some(cur) => r[col] = cur + val
    None => r[col] = val
  }
}

///|
/// Overwrite sparse entry `(row, col)` with `val`.
pub fn SparseLinearBuilder::set(
  self : SparseLinearBuilder,
  row : Int32,
  col : Int32,
  val : Double,
) -> Unit {
  let r = self.rows[row]
  r[col] = val
}

///|
/// Solve dense linear system `A * x = b` of dimension `n x n` using Gaussian elimination
/// with scaled partial pivoting.
/// `a` is row-major length `n * n` (not mutated); `b` has length `n` (not mutated).
pub fn solve_linear_system(
  n : Int32,
  a : Array[Double],
  b : Array[Double],
  iter_num : Int32,
) -> Result[Array[Double], EpanetError] {
  if n == 0 {
    return Ok([])
  }
  let mat = Array::make(n * n, 0.0)
  let rhs = Array::make(n, 0.0)
  let scale = Array::make(n, 0.0)
  for i in 0..<n {
    rhs[i] = b[i]
    let mut row_max = 0.0
    let base = i * n
    for j in 0..<n {
      let v = a[base + j]
      mat[base + j] = v
      let av = v.abs()
      if av > row_max {
        row_max = av
      }
    }
    if row_max < 1.0e-18 {
      return Err(
        SingularMatrix(
          iter_num,
          "zero or near-zero row at index " + i.to_string(),
        ),
      )
    }
    scale[i] = row_max
  }

  for k in 0..<n {
    let mut piv = k
    let mut best_ratio = -1.0
    for i in k..<n {
      let ratio = mat[i * n + k].abs() / scale[i]
      if ratio > best_ratio {
        best_ratio = ratio
        piv = i
      }
    }
    if best_ratio < 1.0e-16 || mat[piv * n + k].abs() < 1.0e-18 {
      return Err(
        SingularMatrix(
          iter_num,
          "singular Jacobian at pivot column " + k.to_string(),
        ),
      )
    }
    if piv != k {
      let bk = k * n
      let bp = piv * n
      for j in k..<n {
        let tmp = mat[bk + j]
        mat[bk + j] = mat[bp + j]
        mat[bp + j] = tmp
      }
      let tr = rhs[k]
      rhs[k] = rhs[piv]
      rhs[piv] = tr
      let ts = scale[k]
      scale[k] = scale[piv]
      scale[piv] = ts
    }
    let pivot_val = mat[k * n + k]
    for i in (k + 1)..<n {
      let factor = mat[i * n + k] / pivot_val
      if factor != 0.0 {
        mat[i * n + k] = 0.0
        let bi = i * n
        let bk = k * n
        for j in (k + 1)..<n {
          mat[bi + j] -= factor * mat[bk + j]
        }
        rhs[i] -= factor * rhs[k]
      }
    }
  }

  let x = Array::make(n, 0.0)
  let mut idx = n - 1
  while idx >= 0 {
    let mut sum = rhs[idx]
    let bi = idx * n
    for j in (idx + 1)..<n {
      sum -= mat[bi + j] * x[j]
    }
    let val = sum / mat[bi + idx]
    if !val.is_finite() {
      return Err(
        SingularMatrix(
          iter_num,
          "non-finite solution entry at row " + idx.to_string(),
        ),
      )
    }
    x[idx] = val
    idx -= 1
  }
  Ok(x)
}

///|
/// Compute a symmetric Approximate Minimum-Degree (AMD/MD) fill-reducing permutation
/// for the sparse hydraulic Jacobian, deferring zero-diagonal augmented saddle-point
/// rows/columns (`PRV`/`PSV` Lagrange multipliers) to the tail.
pub fn compute_min_degree_ordering(
  builder : SparseLinearBuilder,
) -> Array[Int32] {
  let n = builder.n
  let adj : Array[Map[Int32, Bool]] = []
  let deferred : Array[Bool] = Array::make(n, false)
  for i in 0..<n {
    adj.push(Map([]))
    let diag = match builder.rows[i].get(i) {
      Some(v) => v.abs()
      None => 0.0
    }
    if diag < 1.0e-18 {
      deferred[i] = true
    }
  }
  for i in 0..<n {
    builder.rows[i].each(fn(j, v) {
      if i != j && v.abs() > 1.0e-30 {
        adj[i][j] = true
        adj[j][i] = true
      }
    })
  }
  let eliminated = Array::make(n, false)
  let perm : Array[Int32] = []
  let deferred_list : Array[Int32] = []
  for i in 0..<n {
    if deferred[i] {
      deferred_list.push(i)
      eliminated[i] = true
    }
  }
  let active_count = n - deferred_list.length()
  for _ in 0..<active_count {
    let mut best_u : Int32 = -1
    let mut best_deg : Int32 = 2147483647
    for i in 0..<n {
      if !eliminated[i] {
        let d = adj[i].length()
        if d < best_deg {
          best_deg = d
          best_u = i
          if d <= 1 {
            break
          }
        }
      }
    }
    if best_u < 0 {
      break
    }
    eliminated[best_u] = true
    perm.push(best_u)
    // Collect active neighbors of best_u and connect clique (capped to prevent O(d^2) blowup)
    let nbrs : Array[Int32] = []
    adj[best_u].each(fn(nb, _) {
      if !eliminated[nb] {
        nbrs.push(nb)
        adj[nb].remove(best_u)
      }
    })
    let deg = nbrs.length()
    if deg >= 2 && deg <= 24 {
      for a in 0..<deg {
        let na = nbrs[a]
        for b in (a + 1)..<deg {
          let nb = nbrs[b]
          adj[na][nb] = true
          adj[nb][na] = true
        }
      }
    }
  }
  for d in deferred_list {
    perm.push(d)
  }
  perm
}

///|
/// Solve sparse linear system `A * x = b` directly using a caller-supplied fill-reducing
/// permutation `perm` and flat sparse-accumulator (SPA) scaled partial-pivoting LU elimination.
/// Avoids hash-map probes and per-row allocations inside the elimination loop while preserving
/// exact scaled partial-pivoting stability on indefinite PRV/PSV/PBV saddle-point Jacobians.
pub fn solve_sparse_lu_with_perm(
  builder : SparseLinearBuilder,
  b : Array[Double],
  perm : Array[Int32],
  iter_num : Int32,
) -> Result[Array[Double], EpanetError] {
  let n = builder.n
  if n == 0 {
    return Ok([])
  }
  let inv_perm = Array::make(n, 0)
  for new_i in 0..<n {
    inv_perm[perm[new_i]] = new_i
  }

  // Permute rows, columns, and rhs into flat row-compressed arrays + active column buckets
  let row_cols : Array[Array[Int32]] = []
  let row_vals : Array[Array[Double]] = []
  let col_rows : Array[Array[Int32]] = []
  let rhs = Array::make(n, 0.0)
  let scale = Array::make(n, 0.0)
  for _ in 0..<n {
    row_cols.push([])
    row_vals.push([])
    col_rows.push([])
  }
  for new_r in 0..<n {
    let old_r = perm[new_r]
    rhs[new_r] = b[old_r]
    let mut rmax = 0.0
    let rc = row_cols[new_r]
    let rv = row_vals[new_r]
    builder.rows[old_r].each(fn(old_c, v) {
      let av = v.abs()
      if av > 1.0e-30 {
        let new_c = inv_perm[old_c]
        rc.push(new_c)
        rv.push(v)
        col_rows[new_c].push(new_r)
        if av > rmax {
          rmax = av
        }
      }
    })
    if rmax < 1.0e-18 {
      return Err(
        SingularMatrix(
          iter_num,
          "zero or near-zero row at index " + old_r.to_string(),
        ),
      )
    }
    scale[new_r] = rmax
  }

  let row_used = Array::make(n, false)
  let elim_row = Array::make(n, -1)
  let cand_seen = Array::make(n, -1)
  let work = Array::make(n, 0.0)
  let work_mark = Array::make(n, 0)
  let mut stamp : Int32 = 0

  // Reusable per-step buffers (avoiding allocations inside the elimination loop)
  let active_rows : Array[Int32] = []
  let active_pos : Array[Int32] = []
  let active_val : Array[Double] = []
  let piv_cols : Array[Int32] = []
  let piv_vals : Array[Double] = []

  // Sparse Gaussian elimination with scaled partial pivoting and O(1) SPA scatter/gather
  for k in 0..<n {
    let cands = col_rows[k]
    active_rows.clear()
    active_pos.clear()
    active_val.clear()
    let mut piv : Int32 = -1
    let mut best_ratio = -1.0
    let mut piv_val = 0.0
    for r in cands {
      if row_used[r] || cand_seen[r] == k {
        continue
      }
      cand_seen[r] = k
      let rc = row_cols[r]
      let rv = row_vals[r]
      let mut found_pos : Int32 = -1
      for idx in 0..<rc.length() {
        if rc[idx] == k {
          found_pos = idx
          break
        }
      }
      if found_pos < 0 {
        continue
      }
      let v = rv[found_pos]
      active_rows.push(r)
      active_pos.push(found_pos)
      active_val.push(v)
      let ratio = v.abs() / scale[r]
      if ratio > best_ratio {
        best_ratio = ratio
        piv = r
        piv_val = v
      }
    }
    if piv < 0 || best_ratio < 1.0e-16 || piv_val.abs() < 1.0e-18 {
      return Err(
        SingularMatrix(
          iter_num,
          "singular sparse Jacobian at pivot column " + perm[k].to_string(),
        ),
      )
    }
    row_used[piv] = true
    elim_row[k] = piv

    // Extract pivot row entries with column > k
    piv_cols.clear()
    piv_vals.clear()
    let p_rc = row_cols[piv]
    let p_rv = row_vals[piv]
    for idx in 0..<p_rc.length() {
      let c = p_rc[idx]
      let v = p_rv[idx]
      if c > k && v.abs() > 1.0e-30 {
        piv_cols.push(c)
        piv_vals.push(v)
      }
    }
    let n_piv = piv_cols.length()
    let rhs_piv = rhs[piv]

    for ai in 0..<active_rows.length() {
      let r = active_rows[ai]
      if r == piv {
        continue
      }
      let pos_k = active_pos[ai]
      let a_rk = active_val[ai]
      let rc = row_cols[r]
      let rv = row_vals[r]
      // Swap-remove column k from row r
      let last = rc.length() - 1
      if pos_k != last {
        rc[pos_k] = rc[last]
        rv[pos_k] = rv[last]
      }
      ignore(rc.pop())
      ignore(rv.pop())
      if a_rk.abs() <= 1.0e-30 {
        continue
      }
      let factor = a_rk / piv_val
      rhs[r] -= factor * rhs_piv
      if n_piv == 0 {
        continue
      }
      stamp += 1
      for idx in 0..<rc.length() {
        let c = rc[idx]
        work[c] = rv[idx]
        work_mark[c] = stamp
      }
      for pi in 0..<n_piv {
        let c = piv_cols[pi]
        let delta = -factor * piv_vals[pi]
        if work_mark[c] == stamp {
          work[c] += delta
        } else if delta.abs() > 1.0e-30 {
          work[c] = delta
          work_mark[c] = stamp
          rc.push(c)
          rv.push(delta)
          col_rows[c].push(r)
        }
      }
      let mut w = 0
      for idx in 0..<rc.length() {
        let c = rc[idx]
        let nv = work[c]
        if nv.abs() > 1.0e-30 {
          rc[w] = c
          rv[w] = nv
          w += 1
        }
      }
      while rc.length() > w {
        ignore(rc.pop())
        ignore(rv.pop())
      }
    }
  }

  // Sparse back substitution
  let y = Array::make(n, 0.0)
  let mut k = n - 1
  while k >= 0 {
    let p = elim_row[k]
    let mut sum = rhs[p]
    let mut diag = 0.0
    let rc = row_cols[p]
    let rv = row_vals[p]
    for idx in 0..<rc.length() {
      let c = rc[idx]
      let v = rv[idx]
      if c == k {
        diag = v
      } else if c > k {
        sum -= v * y[c]
      }
    }
    let val = sum / diag
    if !val.is_finite() {
      return Err(
        SingularMatrix(
          iter_num,
          "non-finite sparse solution entry at row " + perm[k].to_string(),
        ),
      )
    }
    y[k] = val
    k -= 1
  }

  // Unpermute solution back to original ordering
  let x = Array::make(n, 0.0)
  for new_i in 0..<n {
    x[perm[new_i]] = y[new_i]
  }
  Ok(x)
}

///|
/// Solve sparse linear system `A * x = b` directly using Approximate Minimum-Degree (MD)
/// fill-reducing ordering and sparse scaled partial-pivoting LU elimination.
/// Preserves exact numerical stability on indefinite augmented PRV/PSV saddle-point systems
/// while avoiding `O(N^2)` dense allocation on large municipal pipe networks.
pub fn solve_sparse_lu(
  builder : SparseLinearBuilder,
  b : Array[Double],
  iter_num : Int32,
) -> Result[Array[Double], EpanetError] {
  let n = builder.n
  if n == 0 {
    return Ok([])
  }
  let perm = compute_min_degree_ordering(builder)
  solve_sparse_lu_with_perm(builder, b, perm, iter_num)
}

///|
/// Solve a sparse linear system using a precomputed MD permutation when `n > 40`,
/// or cache-resident dense Gaussian elimination when `n <= 40`.
pub fn solve_sparse_linear_system_with_perm(
  builder : SparseLinearBuilder,
  b : Array[Double],
  perm : Array[Int32],
  iter_num : Int32,
) -> Result[Array[Double], EpanetError] {
  let n = builder.n
  if n == 0 {
    return Ok([])
  }
  if n <= 40 {
    let dense = Array::make(n * n, 0.0)
    for i in 0..<n {
      let base = i * n
      builder.rows[i].each(fn(j, v) { dense[base + j] = v })
    }
    return solve_linear_system(n, dense, b, iter_num)
  }
  if perm.length() == n {
    solve_sparse_lu_with_perm(builder, b, perm, iter_num)
  } else {
    solve_sparse_lu(builder, b, iter_num)
  }
}

///|
/// Solve a sparse linear system assembled with `SparseLinearBuilder`, automatically
/// selecting cache-resident dense elimination for small systems (`n <= 40`) and
/// MD-ordered sparse LU elimination (`solve_sparse_lu`) for larger networks (`n > 40`).
pub fn solve_sparse_linear_system(
  builder : SparseLinearBuilder,
  b : Array[Double],
  iter_num : Int32,
) -> Result[Array[Double], EpanetError] {
  solve_sparse_linear_system_with_perm(builder, b, [], iter_num)
}
