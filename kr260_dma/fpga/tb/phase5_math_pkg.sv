package phase5_math_pkg;
  function automatic longint signed sat(input longint signed x);
    if(x>8388607) return 8388607;
    if(x< -8388608) return -8388608;
    return x;
  endfunction
  function automatic longint signed mul(input longint signed a,b);
    return sat((a*b)>>>23);
  endfunction
endpackage
