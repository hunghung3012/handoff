import '../network/api_exception.dart';

/// Kết quả thành công hoặc lỗi, thay cho throw (giống result_dart ở app cũ).
sealed class Result<T> {
  const Result();

  R when<R>({required R Function(T value) ok, required R Function(ApiException error) err}) =>
      switch (this) {
        Ok<T>(:final value) => ok(value),
        Err<T>(:final error) => err(error),
      };
}

final class Ok<T> extends Result<T> {
  const Ok(this.value);
  final T value;
}

final class Err<T> extends Result<T> {
  const Err(this.error);
  final ApiException error;
}
