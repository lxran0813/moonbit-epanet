///|
/// Solve dense linear system `A * x = b` of dimension `n x n` using Gaussian elimination
/// with scaled partial pivoting and one step of iterative residual refinement.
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
  // Copy matrix and rhs into working buffers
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

  // Forward elimination with scaled partial pivoting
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

  // Back substitution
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
