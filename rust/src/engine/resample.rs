//! 파일 샘플레이트 → 출력 장치 샘플레이트 (스테레오 인터리브). 같으면 그대로 통과한다.

use anyhow::{anyhow, Result};
use rubato::audioadapter_buffers::direct::InterleavedSlice;
use rubato::{
    Async, FixedAsync, Indexing, Resampler as _, SincInterpolationParameters, SincInterpolationType,
    WindowFunction,
};

const CHANNELS: usize = 2;
const CHUNK_FRAMES: usize = 1024;

pub struct Resampler {
    inner: Option<Async<f32>>,
    /// 한 덩어리(CHUNK_FRAMES)가 찰 때까지 모으는 입력.
    pending: Vec<f32>,
    out_buf: Vec<f32>,
}

impl Resampler {
    pub fn new(in_rate: u32, out_rate: u32) -> Result<Self> {
        if in_rate == out_rate {
            return Ok(Self { inner: None, pending: Vec::new(), out_buf: Vec::new() });
        }
        let params = SincInterpolationParameters::new(256, WindowFunction::BlackmanHarris2)
            .oversampling_factor(128)
            .interpolation(SincInterpolationType::Cubic);
        let inner = Async::<f32>::new_sinc(
            out_rate as f64 / in_rate as f64,
            1.0,
            &params,
            CHUNK_FRAMES,
            CHANNELS,
            FixedAsync::Input,
        )
        .map_err(|e| anyhow!("resampler: {e}"))?;
        let out_buf = vec![0.0; inner.output_frames_max() * CHANNELS];
        Ok(Self { inner: Some(inner), pending: Vec::with_capacity(CHUNK_FRAMES * CHANNELS * 2), out_buf })
    }

    /// [input]을 받아 바꿀 수 있는 만큼 [out] 뒤에 붙인다. 나머지는 다음 호출이나 [flush]까지 남긴다.
    pub fn process(&mut self, input: &[f32], out: &mut Vec<f32>) -> Result<()> {
        let Some(rs) = self.inner.as_mut() else {
            out.extend_from_slice(input);
            return Ok(());
        };
        self.pending.extend_from_slice(input);
        loop {
            let need = rs.input_frames_next();
            if self.pending.len() < need * CHANNELS {
                return Ok(());
            }
            let max_out = rs.output_frames_max();
            let inp = InterleavedSlice::new(&self.pending[..need * CHANNELS], CHANNELS, need)
                .map_err(|e| anyhow!("resampler input: {e:?}"))?;
            let mut outa = InterleavedSlice::new_mut(&mut self.out_buf, CHANNELS, max_out)
                .map_err(|e| anyhow!("resampler output: {e:?}"))?;
            let (used, written) =
                rs.process_into_buffer(&inp, &mut outa, None).map_err(|e| anyhow!("resample: {e}"))?;
            out.extend_from_slice(&self.out_buf[..written * CHANNELS]);
            self.pending.drain(..used * CHANNELS);
        }
    }

    /// 끝에 남은 입력(한 덩어리보다 짧은)을 무음으로 채워 내보낸다.
    pub fn flush(&mut self, out: &mut Vec<f32>) -> Result<()> {
        let Some(rs) = self.inner.as_mut() else { return Ok(()) };
        let left = self.pending.len() / CHANNELS;
        if left == 0 {
            return Ok(());
        }
        let need = rs.input_frames_next();
        self.pending.resize(need * CHANNELS, 0.0);
        let max_out = rs.output_frames_max();
        let inp = InterleavedSlice::new(&self.pending[..], CHANNELS, need)
            .map_err(|e| anyhow!("resampler input: {e:?}"))?;
        let mut outa = InterleavedSlice::new_mut(&mut self.out_buf, CHANNELS, max_out)
            .map_err(|e| anyhow!("resampler output: {e:?}"))?;
        let idx = Indexing::new().partial_len(left);
        let (_, written) =
            rs.process_into_buffer(&inp, &mut outa, Some(&idx)).map_err(|e| anyhow!("resample: {e}"))?;
        out.extend_from_slice(&self.out_buf[..written * CHANNELS]);
        self.pending.clear();
        Ok(())
    }

    /// 출력 쪽 앞머리 지연(프레임). 오프라인 변환에서는 이만큼 앞을 잘라 낸다.
    pub fn delay(&self) -> usize {
        self.inner.as_ref().map_or(0, |rs| rs.output_delay())
    }

    /// 탐색 뒤: 남은 입력과 내부 상태를 버린다.
    pub fn reset(&mut self) {
        self.pending.clear();
        if let Some(rs) = self.inner.as_mut() {
            rs.reset();
        }
    }
}
